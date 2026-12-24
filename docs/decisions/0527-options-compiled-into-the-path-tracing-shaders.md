# 0527. The current options are compiled into the path tracing shaders, and small passes run beside large ones

- **Status** Accepted 2026-12-23, in the performance round "turbo".
- **Scope** Runtime patches ([runtime/README.md](../../runtime/README.md)). Package only, no loader change. The compiled
  options on NVIDIA cards only.

## Context

- At 3840x2160 the graphics card limits the frame rate. Its largest passes are the path tracing passes, and each of them
  is one shader that holds every feature of the renderer behind options in its constant buffer: two skies, water, terrain,
  portals, sparse rendering, debug views and more.
- **Code that never runs still costs time.** The driver reserves registers for it, and where they do not suffice it moves
  values to memory and back. The shader of the primary rays needed 9,216 bytes of such spill space for each thread; with
  the options' values known to the compiler it needs 512, and its code shrinks from 932 to 400 KB.
- More versions at build time are no way out: they would multiply 700 shaders, the download and the first start.
- **The card runs dry at the end of a large pass**, while its last rays finish and the barrier in front of the next pass
  waits for them. Small passes that no path tracing pass depends on stood in the row like all others.

## Decision

1. **The renderer compiles versions of these passes on the player's computer, with the values their options have at the
   moment** (`rtx.bakeShaderOptions`, on). Loads of an option from the constant buffer become constants in the SPIR-V.
   Nothing else changes in the shader.
2. **Only switches, modes and counts are compiled in** (`isRaytraceOption` and `isCompositeOption` list them). What moves
   while someone plays (camera, sun, time of day, weather, fog, brightness, every slider with decimals) stays in the
   constant buffer, so a day that passes compiles nothing.
3. **A version is used only while every option it was compiled with has its value in the constants of that very
   dispatch.** Otherwise the pass runs its general shader in the same frame. No frame waits and none uses an outdated
   value.
4. **A version is compiled when its values have held for 1.5 seconds** and the pass ran 30 times with them, on one thread
   at the lowest priority, after the general shaders. No rendering thread waits for a lock it holds. Each pass keeps four
   versions; one that was out of use for ten seconds makes room. From the fifth on, values have to hold longer each time.
5. **Values of tools** (debug views, object picking) **and passes with little code are left alone.** When the driver
   refuses a version, the general shader stays in use. On the cards of other makers nothing is compiled: what their
   drivers make of it was never measured.
6. **Small passes run beside large ones** (`rtx.overlapPasses`, a set of bits, all on): the NEE cache update and the
   Enhanced sky's lookup tables beside the primary rays, its haze and clouds beside the path tracing passes. Each is
   recorded right in front of a large pass, behind the barrier that pass needs anyway and without one between the two.
   Dependent passes keep their order, and every pass reads and writes what it did before.
7. **In the same shaders and passes:** RTXDI derives a surface's tangent frame once for all the lights it weighs at it;
   slots that a pipeline's shaders do not declare are left out of its layout; both of a frame's top-level structures are
   built in one call; the lens flare is metered once for four tiles and skips the ghosts beyond their widest rim; the
   terrain's cascades are defined on a map without baked terrain, where they had held another number in every launch.

## Consequences

- **A frame at 3840x2160** with one 131,000-vertex character on gm_construct (RTX 5090), `rtx.bakeShaderOptions` switched
  within one launch (`gpu-fin1`, median frames, other programs used 93 % of the processor): 11.73, 11.56 and 11.29 ms with
  it and 12.14, 12.15 and 12.42 without. With the user's own render options 11.73 and 11.60 against 11.94 and 12.16. Two
  equal sides of that session differ by 0.02 ms. This understates it: in four of the five windows with the option on, the
  indirect light still ran its general shader, and in all five the composite did. An earlier session (`gpu-ov2`) had shown
  11.70 instead of 12.55 with sets of such shaders made by hand, before the renderer compiled them itself.
- **By pass** (the same session, 10th percentiles): primary rays 0.559 instead of 0.785 ms, direct light 0.364 instead of
  0.482, RTXDI's first samples 0.620 instead of 0.669, and once their versions were there the indirect light 1.14 instead
  of 1.44 and the composite 0.129 instead of 0.172. Together some 0.76 ms, a sum of passes and not a measured frame.
- **The passes side by side** (`rtx.overlapPasses`, the same session, median frames of five pairs): 11.34, 11.30, 11.38,
  11.80 and 12.41 ms against 11.52, 11.63, 11.63, 12.24 and 12.95, the last two while the computer got busier.
- RTXDI's first samples with the tangent frame derived once: 0.620 instead of 0.667 ms (`gpu-fin2`, three pairs). Both
  top-level structures in one call: 0.032 ms instead of 0.052 to 0.074 (separate launches).
- The lens flare with the sun in view 0.125 to 0.039 ms, replayed outside the game.
- **Equal output:** a pass run again in the game with the same inputs gives identical outputs with the general shader and
  with its version for the primary rays, the decals, the NEE cache update, RTXDI's first samples and its spatial reuse,
  the direct light, the gradients, NEE and the composite (`gpu-fin2`, with the user's options: a face, glass with decals
  and smoke, a view model and a night with fog; a body without the last two passes, rain and water without five of them).
  RTXDI's temporal pass differs from itself as much as from its version. The lens flare is identical over 46 million
  pixels.
- **Not bit-identical: the indirect light.** 0.2 to 1.4 % of its pixels differ. The 15 looked at one by one differ in the
  last bits only; the largest single difference was 43 in radiance. And one word differs of what a half-transparent
  surface leaves behind for each pixel, where there is no such surface: the direction of an empty one is a zero vector
  normalised. Every reader asks first whether there is one (`AlphaBlendSurface::isValid`). That nobody sees the difference
  in the indirect light rests on the review's scene, averaged over 240 frames. The averaging began when the versions were
  in, and none was compiled during the averaged frames.
  - Without a denoiser 108 and 274 of 518,400 pixels differ steadily from the released renderer's (two ways of tracing),
    51 and 78 with the general shaders, 25 and 26 between two runs of the released renderer. They are single pixels on
    edges, by up to 99 of 255.
  - With ray reconstruction and the packaged file, the option on against off, two noise patterns: +0.003 and +0.009 of 255
    in the mean, 4,860 and 4,842 pixels apart by more than one and none by more than 20. Two runs of the released renderer
    differ in 4,719.
- **Not compared: mirrors and portals.** The room with gm_construct's mirror showed brick in the test copy. The water's
  reflection takes the same way through the replaced primary surface and was compared.
- **Nothing is compiled while an option is dragged or the sun sets** (`gpu-fin2`: 35 values of the number of bounces in
  3.4 seconds, and an afternoon from 15:00 to 19:30 in 4.5), nor when the Remix menu opens. Ten switches in 6 seconds gave
  no more long frames than windows of the same length without one.
- **What compiling costs:** for twelve versions 44 s of one processor thread on the busy computer, at later starts 0.5 s
  from the driver's cache, and 50 to 170 MB of memory at most.
- After a map has loaded, or a rendering setting has changed, it takes some seconds until the versions are there. Until
  then the game runs as before.
- The game's exit waits for the version that is just being compiled, some seconds (the longest took 11 s on the busy
  computer).
- A new option of the renderer is compiled in when its name begins with `enable` or `disable` or when it is added to the
  list, and it must always be set. A merge with upstream needs a look at that list.

## Alternatives considered

- **Reordering RTXDI's loop over the candidates:** 0.706 to 1.346 ms in the game. Early exits in that loop: 7
  microseconds, and not identical.
- **Leaving out the shadow ray for a light that adds nothing, and one opacity path for all shadow rays:** each gained 0.04
  ms, and in the review's test scene direct light came and went on edges. Both were taken out again.
- **Compiling in decimal numbers that stand still, and the options of small passes:** nothing gained.
- **No decal pass where the primary ray met no decal:** 0.057 ms, but 11 to 55 pixels a frame lose a decal at its edge.
