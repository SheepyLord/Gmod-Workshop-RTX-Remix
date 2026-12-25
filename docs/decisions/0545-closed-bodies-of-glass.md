# 0545. Closed bodies of glass

- **Status** Accepted 2026-12-24, in the round "alive".
- **Scope** runtime patch 0165, used by the glass add-on's materials
  ([0550](0550-broken-glass-has-a-look-of-its-own.md)). Package only.

## Context

The rims of cut panes and flying splinters were black: the renderer lost count of inside and outside where two walls
touch, and after eleven faces, and absorbed the way through the room's air as if it were glass. 92 to 96 % of the rays
by a rim ended black (`test_solid_glass`: 95.8 %).

## Decision

1. **A material input `solid_glass`**, off by default, says: a closed body of clear glass whose triangles look
   outwards. For it, a path that meets the back of a face was inside; absorption goes over no more than the distance
   the colour was written for; both faces of a pane mirror (8 % head on instead of 4); decals are laid on it without
   multiplying their opacity twice; its normal map counts as written, not at the strength of the water's waves.
2. **For every glass and water**, a path that has used up its faces is no longer held to be inside, and a bounced ray
   that is bent into it is tinted by its way there alone: since 2024 it also took the colour of the whole measurement
   distance at each hit, and two faces of green glass left 5 % of the light.

## Consequences

- Black rays by a rim: 0.7 % (the same test).
- Maps' own glass and water keep their look but for point 2: what is lit only by bounced light behind or below them
  gets a little brighter.
- Whoever sets the input must wind the triangles outwards.
- Under water a path counts as inside already. It goes straight on through such a body and stays in the water (runtime
  patch 0182), or our glass in a lake is a blue mirror of the sky. The same holds behind a window of a single sheet.
