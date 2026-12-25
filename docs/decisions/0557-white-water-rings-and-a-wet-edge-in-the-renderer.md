# 0557. White water, rings, wind and a wet edge are drawn on the water by the renderer

- **Status** Accepted 2026-12-24, in the round "alive". The foam (decision 1) is replaced by
  [0570](0570-white-water-is-a-film-and-a-cloud.md), which also makes the wet edge lighter.
- **Scope** runtime patches 0177 and 0178. Package only.

## Context

Foam, the rings of single drops and small wind waves are finer than a mesh of 4 units can carry, and textures that
scroll over water show their repetition.

## Decision

1. **Foam.** A torus of 512 x 512 nodes around the camera keeps how much foam lies where; the flow that RTX Water
   sends carries it, and it wears off. Where foam lies a camera ray hits a white, opaque surface; where the lace is
   finer than a pixel, a share of the frames does. The lace is torn from the start, its holes grow until threads are
   left, and half of what is seen goes in about a second. New foam goes on with the pattern of the water it falls
   into: with a pattern that began afresh at every deposit the wake of a drawn body showed ribs.
2. **Rings.** Every drop leaves a ring for a second, worked out for each pixel, and rain does so everywhere under the
   open sky.
3. **Wind waves** come from the spectra of the renderer's own water simulation. They are off: calm water is a mirror
   ([0430](0430-rtx-water-is-calm-by-default.md)).
4. **A wet edge.** Ground and walls are dark and smooth a hand's breadth above water that has air over it, as other
   wet things look ([0548](0548-wet-things.md)); maps often let their water run on under the ground. Waves and foam
   fade out some 900 units from the camera, before the torus repeats.

## Consequences

- Only what the camera sees directly has it; reflections see the mesh as it is.
- All of it is off where no water is near, and has an option each (Remix menu, Developer Settings, Rendering, Water).

## Alternatives considered

- **Foam as a closed white sheet that opens later**: it looked like snow.
