# 0710. Foam covers a share of the water and opens by holes

- **Status** Accepted 2026-12-30: the user's "Apply realistic foam as an amendment current water simulation. Make this
  adjustable." Replaces the look of the film of [0570](0570-white-water-is-a-film-and-a-cloud.md) (its decisions 3 and 5
  and the numbers of 6); the cloud of air under it, its light and its shadow stay.
- **Scope** runtime patch 0256. Package only.

## Context

The film was one flat white with blurred edges, opened by equal cells: a torn plastic bag. It had no bubbles, no thickness
and no relief, and its brightness changed with the distance, because the cells were blurred to a mean by hand.

## Decision

1. **An amount is a share.** 0.3 of foam covers three tenths of the water, more than 1 lies thicker. The area of a whitecap
   wears off by its share (Callaghan and others 2012), so the numbers mean something: after `foamSeconds` a splash is
   nearly gone.
2. **One pattern, drawn once on the GPU** (1,024 texels for 96 units): holes are born at random places and times and grow
   until they meet, as old foam in the surf opens. Strings and knots stay between them, and all of it is bubbles. A
   texel holds the amount at which its place opens. No picture file ships.
3. **The values are spread evenly, and each smaller version of the pattern keeps their mean and variance** (the idea of Dupuy
   and Bruneton 2012). So foam is as white from afar as from near, and does not shimmer. A unit test compares six
   distances.
4. **The pattern moves with the water**: two phases of it take turns (Vlachos 2010), each carried for three seconds, blended
   without losing contrast (Heitz and Neyret 2018).
5. **Foam leads its pixel.** Where it covers about half of one the denoiser and the upscaler follow the foam, not the ground
   under the water.

## Consequences

- The shaders of the primary rays got a little smaller: texture reads instead of 27 hashed cells.
- Reflections still see the water without foam.

## Alternatives considered

- **Foam as an opaque surface**: noise at every soft edge, tried in December. **A picture made by hand or found**: a
  licence to carry, and nothing in it says when a place opens. **A finer grid that holds the strings themselves**: sixteen
  times the memory for bubbles that still would not show.
