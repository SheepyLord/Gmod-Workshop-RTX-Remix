# 0549. Moving water has motion, and water behind something clear keeps the sky it mirrors

- **Status** Accepted 2026-12-24, in the round "alive".
- **Scope** runtime patches 0173 to 0175, made for RTX Water's core
  ([0543](0543-rtx-waters-core-the-same-waves-for-less.md)). Package only.

## Context

- A splash is another mesh in every picture, and a new mesh of the Remix API has no yesterday in the renderer: its
  drops had no motion, and ray reconstruction smeared them.
- Only the first clear surface on a path splits its reflection off; past it the path follows what shines through. A
  lake seen through a drop, a glass or a window had lost the sky it mirrors and was dark green.

## Decision

1. **`rtxwater_CreateMovingMesh`** takes the arguments of the API's batched meshes; bytes 48 to 59 of each vertex say
   where it was in the picture before, read through a slice of the same vertex buffer. The copies of such meshes use
   recycled memory.
2. **Where a path that is past the first clear surface enters water**, one ray along the mirrored direction finds out
   whether anything opaque stands in its way. If not, the path keeps that direction and what is left of the light, and
   its next hit adds the sky there. Only where water of ours is near.

## Consequences

- Drops stay sharp while they fly: 20 to 50 % more sharp edges in the air (in the renderer without the game).
- A moving mesh counts its motion in the picture it is made in; a later draw of the same mesh stands still.
- Nothing opaque is mirrored there still.
