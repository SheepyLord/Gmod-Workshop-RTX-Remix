# cl_kinds.lua

Says what kind of water each body of water of the map is, once after the map's start, and tells the renderer which of them lie still
([ADR 0713](../../../../../../../../docs/decisions/0713-each-water-of-a-map-by-itself.md)).

- **Bodies.** `K.Bodies(plane)` joins the faces of `cl_surface.lua` that touch each other. Beside an edge lies another face or a
  shore. Water that the map's `sky_camera` sees from near by belongs to the 3D skybox and is left out.
- **Signs.** `K.Look(body)` traces down, up and across the shore at up to 14 and 20 places. `K.Matter(trace)` tells
  what grew (rock, sand, terrain) from what was built (tile, concrete, straight brush faces) by the material's name and its surface property.
- **Judgement.** `K.Judge(facts, names)` adds up what speaks for a pool and for open water, and gives the reasons in words. In doubt
  it is a pool.
- **Words.** `K.Of(body)`: the player's word (`K.Choose`, kept in `data/rtx_water/kinds/<map>.json`), then the map's
  (`kinds` of its `RTXWater_MapProfile`), then the judgement.
- `K.Still(body)` says whether that choice and `rtx_water_pools_calm` protect the surface from waves. The roof flag
  alone shelters the water from wind. `K.Tell()` runs `RTXWater_PoolRulesChanged(bodies)` on the first classification
  and when that protection changes. A change made while Source draws waits until the renderer returns.
- **The page** asks which water the player looks at (`K.Ask`); the answer comes with the next picture (`K.seen`), for only while it
  draws does the game say where the view is.
- **The renderer** gets `rtx.gmod.water.kinds`: for each still or roofed body its flags (1 pool, 2 roof), a point and a box. An
  older renderer refuses the option, and the page greys the rows.

The work runs in a coroutine, a millisecond of a frame, and leaves no hook. `rtx_water_status` prints each body with its size and the
reasons. `RTXWater_KindsFound(bodies)` runs when it is done. Setting: `rtx_water_pools_calm`.
