# 0559. New parts of the renderer cost nothing where nobody uses them, and a bad pixel stays alone

- **Status** Accepted 2026-12-24, in the round "alive".
- **Scope** runtime patch 0169 (the switch) and runtime patch 0163 (the guard). Package only. Extends
  [0527](0527-options-compiled-into-the-path-tracing-shaders.md).

## Context

- Light on particles, closed bodies of glass, lamps in mirrors and wet things live in shaders that every pixel runs.
  By NVIDIA's driver the primary rays went from 250 to 255 registers and spilled 14 KB to memory, also where nothing
  of them is to be seen: a feature that is off by a value in the constants still takes registers, because the driver
  reserves them for the widest place of the whole shader. A review found it.
- Whole pictures went black for a moment in a bench while glass broke. The cause was a shader that was still being
  compiled (RESEARCH), but the search showed that `sanitizeRadianceHitDistance`, through which all light goes, did not
  sanitize, and that nothing stopped a pixel without a number on its way into ray reconstruction, whose history would
  spread it.

## Decision

1. **One switch for all of them is compiled in** (`GlassLightArgs::enableMatter`): true while a frame of the last half
   minute had closed bodies of glass, sprites to light, wet things, or glass or water with a lamp to mirror. While a
   version is compiled in the background the general shaders are used, as with every other option.
2. **Light, the finished picture, hit distances, motion vectors and guide normals are tested on their bits** before
   anything that remembers gets them, one comparison each, and light is kept within what a picture of half floats can
   hold.

## Consequences

- Scenes without these things have the driver's numbers of before for the primary rays (250 registers, nothing
  spilled) and nearly so for the direct light. The rays behind mirrors and glass have 243 registers instead of 234:
  the lamps in mirrors stand outside the switch, or a window and a lamp would turn all of it on.
- With them about, the first two spill 7.7 KB and near water up to 11.8.
- Cards without compiled options (all but NVIDIA's) carry the code and skip it; their driver may still reserve
  registers for it. Not measured.
- A new part of the renderer that few scenes need goes behind such a switch from the start.
- In 10,400 checked frames of two sessions with breaking glass and wet characters no pixel was without a number.
