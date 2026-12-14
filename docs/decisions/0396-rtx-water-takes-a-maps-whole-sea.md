# 0396: RTX Water takes a map's whole sea

- Status: Accepted 2026-12-13 (package only)
- Decided by: the user's report of 2026-12-13, relayed by the coordinating session: on a map with lots of water,
  Workshop item 3855408641, RTX Water's simulation quality is low. Claude choosing how.
- Builds on: [0374](0374-rtx-water-high-by-default-and-an-ultra-quality.md) (Simulation quality and the native
  core's fine detail), [0319](0319-rtx-water-and-the-debug-module-on-both-engine-lines.md) (the native core on both
  engine lines).

## Context

Item 3855408641 is `gm_thermae`, the user's map: a city of baths in a sea. Its water is 506 faces of up to 2048 units
on three planes (the sea at height 0, 31,000 by 30,000 units; a lower sea at -6400; a third at -14080): 379,624 of
RTX Water's 64-unit tiles. Measured in the PoC with the released RTX Water:

- Lua cut every face into tiles (`cl_surface.lua`'s discovery) before it chose who draws the water, and the native
  core's adapter (`cl_native.lua`) sent no surface over 8,192 tiles (the core itself took 12,288): "native water tile
  limit". The water fell back to Lua's own meshes and their ring ripples, 21-23 tiles and about 12,000 vertices,
  instead of the simulation. Its start line still said "native core".
- Lua's tiles held 360-525 MB of the client's Lua memory; a start of RTX Water took 1.2 s.
- In the core, every tile kept a 1 KB water mask and every tile beside land its walls, worked out for all of them at
  once within a fixed budget, and its flat meshes had one quad a tile: at the sea's size, hundreds of megabytes and a
  refused budget even past the tile limit.

## Decision

1. **The core takes a whole sea** (its fourth patch, `rtxwater-large-water.patch`, both engine lines' modules):
   - A tile wholly inside one face is found by its corners, is neither clipped nor masked and keeps no piece; such
     tiles share the simulation's one all-water mask.
   - A tile's walls (the mirror images of the land its kernel reads) are worked out when it starts to be simulated and
     dropped when it settles; a full tile among full tiles has none.
   - A block's full tiles are drawn merged into rectangles: a block of open water is one quad instead of 256.
   - `SetSurface` takes up to 1,048,576 tiles (`RTXWaterNative.MaxTiles`), the clip, mask and output budgets count
     the water's edges only. Any server's client Lua reaches it; the bounds stay, at a map's scale.
2. **Lua builds its tiles only to draw the water itself.** Discovery keeps the faces, their bounds, an estimate of the
   tiles from their area and a coarse grid of the faces, from which `S.PlaneAt` and `S.RayHit` answer which water
   lies under a point (bodies, bullets and splashes) with or without tiles. The core is sent what its `MaxTiles` and
   its own face and vertex limits allow (an older core: no more than before); without a core, a surface over 32,768
   tiles keeps the map's own faces with RTX Water's material and no waves from bodies, instead of seconds of Lua and
   hundreds of megabytes.
3. **The start line says what draws the water**, as it turned out: the core with its tile count, Lua's meshes and
   why the core refused, or the map's faces.

## Consequences

- On `gm_thermae` the simulation runs as on any map, at the chosen Simulation quality: the native core with all
  379,624 tiles in 1,614 static meshes, waves simulated where they are (54-805 tiles in the PoC run), a start of RTX
  Water in 0.3 s instead of 1.2 s, and RTX Water's Lua memory about 70-95 MB instead of 360-525 MB.
- Maps the core took before draw as before: `wavetest` dumps of every scenario are byte-identical between the earlier
  module and this one, and `wavetest check` adds tiles given as full against the same tiles with masks (bit for bit,
  by a wall and around a pillar) and a sea of 360,000 tiles (set up in about 0.1 s and 66 MB, a splash in it as in
  the pool).
- The worst a crafted surface can cost the client grows with the bounds (a map's scale instead of 12,288 tiles);
  client Lua from a server can already cost as much in other ways.
- Tests: `tools/tests/test_rtx_water_large.py` (fails on the earlier Lua), `test_rtx_water_quality.py`, the patch's
  `wavetest check`; the PoC runs before and after ([report](../handover/rtx-off-water-report.md)).
