# 0555. What is seen through water keeps its place on the screen

- **Status** Accepted 2026-12-24, in the round "alive".
- **Scope** runtime patch 0171. Package only.

## Context

The ground under water blurred as soon as the camera moved: the denoiser and frame generation follow the surface or a
point straight behind it, but a refracted point does neither.

## Decision

**The virtual motion of the first thing beyond a level surface is that of the point as it is seen through the
surface**: Fermat's path, found by Newton's method on the tangent in six steps, at most 0.043 pixels off in the unit
test. Ray Reconstruction, NRD, the reservoirs, motion blur and frame generation all use it.

## Consequences

- Walking beside the lake in the game (300 units a second, 1920 x 1080 traced) detail of 4 to 8 pixels keeps 98 % of
  what it has at rest instead of 70, and of 2 to 4 pixels 75 % instead of 35.
- Waves are not followed; the mirror image keeps its own motion.
- With frame generation it was read, not measured.
