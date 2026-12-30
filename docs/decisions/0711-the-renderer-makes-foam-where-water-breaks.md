# 0711. The renderer makes foam where water breaks

- **Status** Accepted 2026-12-30, with [0710](0710-foam-covers-a-share-of-the-water-and-opens-by-holes.md). Extends
  [0557](0557-white-water-rings-and-a-wet-edge-in-the-renderer.md) and
  [0570](0570-white-water-is-a-film-and-a-cloud.md), whose rule "less is sent" stays.
- **Scope** runtime patch 0256. Package only. RTX Water's native core is unchanged.

## Context

Only a hard fall and a body faster than 150 units a second left foam. Shores, piers, waves that break and slow swimmers had
none, and what lay there stood still while waves went through under it.

## Decision

1. **The surface has a speed.** Water at the surface runs down the slope of a wave (du/dt = -g grad h, exact for small waves),
   so the heights that the core sends anyway say how foam sways. The core's eddies and pushes come on top. Foam gets
   thicker where the water runs together and thinner where it parts. Behind whatever moves it is stirred instead: it spreads by
   small eddies. Without them the wake of a boat ended as one white line, for the core's flow closes in behind a hull.
2. **Rays find what stands in the water**: one short ray down and one to the side for each node of the grid, a sixteenth of
   the nodes a frame. The game says nothing, and nothing has to be told: ground, piers, crates, people and boats count.
3. **Foam is born** on the front of steep and high waves, where waves sway against something solid or shallow ground, where
   the flow behind a body is strong, and as single bubbles in heavy rain. A small wave leaves a lace, a large one a white
   film. Walkers and ripples make next to none, and there is none within half a metre of the eye.
4. **Shores lap** when the water has waves: lines of foam run in, break and slide back. How lively says the add-on, from the
   chosen waves. **Calm water leaves its shore clean** ([0430](0430-rtx-water-is-calm-by-default.md)).
5. **Whitecaps lie in the tile of the wind waves.** The wave generator also gives how much the surface is drawn together
   (k times the height), which costs no further transform. They reach the horizon without a further read. Gusts wider than
   the tile pick which are seen, so nothing repeats.
6. **It rests.** Without waves, foam, rain or a lively shore no pass runs, and the memory goes after ten seconds.

## Consequences

- A thing that moves fast is found up to a quarter of a second late, near the camera a fifteenth.
- Wind waves have no height in the mesh, so whitecaps lie on a level surface.

## Alternatives considered

- **More from the native core** (contacts of every body with the water): both engine lines would need new modules, and maps'
  own shores and piers would still be missing. **A map of depths made once**: props and people move.
