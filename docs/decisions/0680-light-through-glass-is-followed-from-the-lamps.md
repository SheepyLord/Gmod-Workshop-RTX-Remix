# 0680. The light that glass and mirrors throw is followed from the lamps and kept in the world

- **Status** Proposed 2026-12-30. Part of the user's order for realistic light and caustics through glass, water and lenses.
- **Scope** Runtime patches 0258 and 0259, described in the fork's `docs/Caustics.md`; the group "Light through glass" of the glass settings
  ([`caustics.lua`](../../glass/addon/lua/nlglass/caustics.lua.md)). The things that throw such light: [ADR 0681](0681-optical-things-are-made-with-one-tool.md).

## Context

- The renderer follows light from the eye. It finds the light behind a lens only by chance, so a lens, a prism or a mirror ball threw a tinted shadow
  and nothing else. Patch 0166 draws bright bands on the floor behind panes of glass, a pattern and not optics; 0172 bends the sun at the game's
  water.
- The user wants what three pictures of an Unreal Engine demo show: long spectra behind a prism, a warm patch beside a mirror, bright discs with
  coloured rims behind a lens, also seen through the glass. That code may not be used here (its licence); its published idea may.
- A caustic is sharp and bright beside dark. A handful of random photons for each pixel looks like noise to the denoiser, which blurs it or lets it
  crawl.
- Players have cards with 8 GB, and the feature must cost nothing where there is no such glass.

## Decision

1. **The light is followed from the lamps, once a frame, on a lattice instead of at random.** Each photon carries how its place changes with the lattice
   and with the refractive index (photon differentials). So a few thousand of them give the whole pattern, edges and rainbow, without noise. Cells
   whose neighbours went another way are cut into 4 x 4, up to twice.
2. **It is stored in the world, not on the screen**, in small pages found by a hash. So it is there for everything that lights a surface: seen
   directly, through glass, in mirrors, and as light that brightens the room. It is made anew: nothing lags behind a prism that turns.
3. **No light twice.** A shadow ray to a lamp whose light the pass throws ends at the body. All other glass, and everything with the feature off, stays
   as it was.
4. **Closed bodies only, named by their material.** Panes of the maps keep patch 0166. The game's water keeps its own light maps.
5. **The work has a fixed room, shared by brightness and size in sight.** One cut gem cannot take it from the others, and what gets less is drawn
   softer, not jagged. Nothing is random, and what was too fine for a share is not tried again while nothing moves: a still scene comes to rest. No
   thread writes more than a few texels, whatever a photon says: light that grazes the ground for miles is left out.
6. **On at medium.** Without such a body near a lamp nothing runs and no memory is held (it goes back after 300 frames, and at once when the game draws
   with its own shaders). Bodies that no light reaches are tried every eighth frame. While nothing moves, low and medium follow the light every second frame.
7. **Colours fan out half as far again as in real glass** (the setting starts at 150 %, 100 % is nature). On brick and concrete real glass looks pale.

## What was measured

RTX 5090, 3840 x 2160, DLSS Performance with Ray Reconstruction, gm_construct at 15:00, medium, 6 seconds each. Another program used the card at times;
runs that it disturbed were repeated.

| | GPU time of the frame, off | on | frame mean / p99, off | on |
|---|---|---|---|---|
| Nothing of glass | 8.51 ms | 8.55 ms | 8.68 / 10.91 ms | 8.73 / 10.39 ms |
| One glass ball, at rest | 9.39 ms | 9.43 ms | 9.60 / 11.44 ms | 9.53 / 10.83 ms |
| Seven bodies, at rest | 9.94 ms | 10.65 ms (high 10.82) | 10.05 / 12.03 ms | 10.83 / 12.92 ms |

The pass itself takes 0.17 to 0.27 ms for one body and 0.38 to 0.46 for seven. With a moving camera, in a test program of the renderer alone: 0.23 to
0.28 ms for one body, 0.37 for six (low 0.26, high 0.48), at 1920 x 1080 the same; the whole frame changes by -0.1 to +0.3 ms, for the shadow rays
through the glass that it replaces are no longer traced. Video memory: 7, 14 or 26 MiB for low, medium and high. The game's own memory does not change
measurably.

The imported renderer on gm_construct, after a review had bounded every loop: five bottle props turning through all poses in low sun, where light grazes the
ground for thousands of units, take 0.51 ms in the pass (median; 90 % below 0.75), and no frame is longer than without the light. The game drawing with its own
shaders holds 2,746 MB of video memory with seven bodies in view, 3,692 before and 3,575 after.

Cards of other makers get no shaders with the options compiled in. With the general ones, a place without any glass takes 7.35 ms instead of 7.28 on the same
card (medians of four runs each, in turns).

A still picture changes from frame to frame by at most one step of 255, as with the feature off, and with a moving camera the light on no part of
the picture jumps more than without it.

Against pictures made of up to 1.5 billion random photons with the same bodies: places, shapes and colours agree; the light behind a cube within 0.5 %, a
lens 1 to 4 %, over a ball's spot 6 %, and a prism's patch within 1 % of direct sunlight on the same wall.

## Alternatives

- **Screen-space splats** (the method of the Unreal Engine demo, *Ray Tracing Gems II*, chapter 30). Sharp and fast, but the light is missing in mirrors
  and behind glass, and in what it lights around it. The user's third picture shows it through the glass.
- **Resampling paths that start at the eye** (specular manifold sampling with ReSTIR) and **bidirectional ReSTIR**. The published times are 18 to 77 ms
  a frame on fast cards.
- **Photons in a ray-tracing structure of boxes.** Building it each frame costs more than the hash, and every reader needs another ray.
- **More bands and patterns on patch 0166.** Never the place where a lens gathers its light.

## Limits

- One branch at each face after the first, at most 5, 8 or 12 faces.
- No beams in fog, and the colours part in the light that is thrown, not in the view through the glass.
- Hollow bodies throw no light and cast no shadow, as all thin glass of the package. What one sees through them is right: a rough one blurs an edge behind it
  over 53 and 146 pixels where a brute-force tracer has 56 and 145 (20 and 40 % rough).
- Beside a brighter light a lamp is left out for a body on which it is less than a hundredth of all.
- With very many bodies the patterns get softer; a faint pattern of the cells can be seen in the spot of a ball from close by.
