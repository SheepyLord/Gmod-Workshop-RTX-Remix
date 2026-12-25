# 0546. Light through closed bodies of glass

- **Status** Accepted 2026-12-24, in the round "alive".
- **Scope** runtime patch 0166. Package only.

## Context

Shadow rays ignored glass; NVIDIA's option for it knows thin glass only and would change every map.

## Decision

**Shadow rays count the faces of bodies with `solid_glass`** ([0545](0545-closed-bodies-of-glass.md)): the way inside,
what the faces mirror away, how far the body bends the light, and behind a pane in the sun a fixed pattern of its
waves. Sums only, for the ray meets the faces in any order. The pattern is a formula, so it has no noise.

## Consequences

- Shards throw shadows with dark outlines and a green core; the sun through a window draws soft bands on the floor.
- No ray more. A frame without such bodies keeps glass out of its shadow rays, as before; with one, every shadow ray
  also stops at other glass and water on its way and goes on, which costs a little on maps with much glass (not
  measured).
