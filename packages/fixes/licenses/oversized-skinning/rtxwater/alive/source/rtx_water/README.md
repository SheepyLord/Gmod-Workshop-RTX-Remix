# RTX Water: native core, wave simulation and build tools

The addon is documented in `docs/RTX_WATER.md` and its wave model in
`docs/rtx_water/wave_simulation.md`. This folder holds
the parts that are built rather than shipped as they are:

- the native core, `gmcl_rtxwater_win64.dll`. The native loader package builder selects the SDK. Use
  tools/ci/build_modules.ps1 -Only rtxwater,rtxwater-classic. Its files:
  - `rtxwater.cpp`: what Lua calls, the worker thread, the meshes handed to Remix and what the renderer is told;
  - `wavesim.h`, `wavesim.cpp`: the wave simulation (4-unit cells);
  - `fineband.h`, `fineband.cpp`: the fine band, waves too short for those cells (2-unit cells, near the eye);
  - `wavemesh.h`, `wavemesh.cpp`: the drawn surface of the simulated tiles and the detail each one gets;
  - `spray.h`, `spray.cpp`: water in the air (drops, crowns, jets);
  - `bead.h`: how one drop is drawn, for spray and strings: its corners, its length, nothing right before the eye;
  - `plunge.h`: what a body that falls in leaves white: one cloud and one ring for all its parts;
  - `cards.h`, `cards.cpp`: white water and air under it, thousands of small cut-out cards that Lua throws (`Clouds`);
  - `breath.h`: air somebody lets go under water, bubble by bubble (`Clouds`, kind 5);
  - `runoff.h`, `runoff.cpp`: water that runs off bodies in strings (`Runoff`);
  - `swirl.h`, `swirl.cpp`: how the water runs along the surface behind what moves, for the renderer's foam;
  - `rtx_water_api.h`, `rtx_wet_api.h` (MIT, copies of the renderer's headers), `water_feed.h`: the renderer's functions
    for water and wet things, looked up by name; every one may be missing.
- `lua_input.h`: what `RTXWaterNative` takes from Lua, which any server's client Lua reaches:
  `SetSurface` validates a complete replacement before committing it, and
  `SetMaterial` keeps the current material when a texture path would leave the game folder.
- `test/`: offline wave scenarios (`build_test.bat`, `wavetest.cpp`, `view.py`; `wavetest check`
  checks the finest drawn surface and the time step and exits 1 on a failure; `coretest.cpp` checks the rest
  of the core the same way: vector code against plain loops, rest, borders, the fine band against deep water,
  flying water; `coretest bench` times it; `cardtest.cpp` checks `bead.h`, `cards.h`, `breath.h` and `runoff.h`), the Lua input
  check (`lua_input_test.cpp`, standard C++ only) and scripted in-game tests on gm_poolrooms'
  canal (`test/ingame/`).
- `tools/`: `build_water.py` builds the Remix mod, tag textures and `cl_data.lua` from
  `presets.json` into `garrysmod/`; `fit_wave_kernel.py` fits the simulation's kernel.

Detail and time step: `Update` draws up to 32 nodes a tile side (`RTXWaterNative.MaxDetail`); at 32 every
other node is a cell and the nodes between are a Catmull-Rom interpolation of the cells, with its slopes.
`SetWaves{ step = s }` sets the simulation's time step (1/60 s by default, kept within 1/240 and 1/30 s); the
per-step constants are scaled so the water behaves the same per second.

Large water: `SetSurface` takes up to `RTXWaterNative.MaxTiles` (1,048,576) tiles, a map's whole sea (gm_thermae:
379,624 on three planes). A tile wholly inside one face is found by its corners, keeps no piece and shares the
simulation's all-water mask; a tile's walls are worked out when it starts to be simulated and dropped when it
settles; a block's full tiles are drawn merged into rectangles (a block of open water is one quad). `wavetest check`
compares full tiles with masks of all water bit for bit and sets up a sea of 360,000 tiles.

Under water: `SetCameraInWater(inWater)`, called by the Lua once per drawn frame before `Flush`, puts the camera
inside the water material while the view is in the water (Remix's camera medium, `SetCameraMediumMaterial` on the
render thread) and out of it when the view leaves the water or the material goes. Seen from below, the surface then
refracts out of the water (Snell's window overhead, total internal reflection past 48.6 degrees at 1.333) and the
view is dimmed with the water's colour; without it Remix took the camera for one in air, so the surface led into
the water and everything above it was dimmed as water, the sky to black. `Stats().cameraInWater` says which;
`RTXWaterNative.Version` is 5, the fork's Version 5 (`a7a2de7`) carried onto these patches.

Version 6 (the native loader's ADR 0543, `rtxwater-alive.patch`). `RTXWaterNative.Can` names what a build does; the add-on asks
for it, and an older add-on works with this core as with Version 5.

- *Cost.* A step is one pass over the tiles that move, with AVX2 and FMA code where the processor has them and the
  plain loops kept beside it (`wave::setVectorCode`, `coretest` compares them). A body that has not moved and a tile
  that nothing stirs are kept but not stepped (`Stats().restingTiles`); `Rest()` tells Lua that nothing is left to do.
  Calm water is drawn in pieces of 128 x 128 tiles that come apart into blocks only while a wave runs in them.
- *Detail.* Every tile with waves is drawn: detail goes down (32, 16, 8, 4 cells a side) before a tile is left out,
  the borders between details are stitched, and waves run out over the last 16 units before water drawn flat.
- *The fine band.* Where something small stirs the water near the eye, up to 96 tiles also carry a height field of
  2-unit cells, pushed with what the first grid cannot carry. Only at 32 cells a side.
- *At the eye.* The view changes from air to water where the eye passes the height of the water at rest. One's own bow
  wave stands higher there, so near an eye that is level with the water the waves are drawn lower (`passEye`): none
  stands more than a degree or two over it, no flank is steep, and the surface passes the eye once. The simulation, bodies and what is
  farther away know nothing of it; `Heights` answers what is drawn.
- *Water in the air.* `SetSpray{ strength, drops, randomness, gravity, bodies, foam }`: with `bodies` every body of
  `SetBodies` throws clear water where a limb goes in or is torn out, as hard as it does. `Drops` and `Burst` add what the
  core does not know of. Drops fall into the moving surface. Until `SetSpray` is called nothing flies.
- *Foam.* A fall faster than 150 units a second by something larger than a melon leaves one cloud and one ring. A body
  that runs or is dragged through the water leaves a narrow trace from some 180 units a second on, none below 150, and
  none in the second after it fell in, and none within half a metre of the eye. Nothing else does. How strong it looks is the renderer's
  (`rtx.gmod.water.foamStrength`). `foam = 0` switches it off: then none is worked out and no call is made
  (`Stats().foamPatches`, `foamTiles` count them). It does not hang on the splashes' strength.
- *For Lua.* `BodyWater(out)` is the water under each body (level, speed, slope), `Heights` the drawn surface at
  points, `Landed()` counts drops that fell in, `Foam` goes to the renderer, `Wet` tells it how wet crates and the
  game's own ragdolls are (up to 32 at once) and, with a second list, where on them (16 zones each); `SetBodies` takes `{ id, shape }` for a body that is where it was. For
  other modules: the export `RTXWater_Heights`.
- *For the renderer*, when it has the functions: where water lies, the waves near the eye (16 x 16 heights a tile,
  32 x 32 of the fine band), white water as it is made, the flow that carries it, landing drops, and flying water
  whose vertices know where they were.

`build/`, `test/build/` and `work/` are local outputs and are not in git.

The package patch also compiles engine_open.cpp/engine_open.h. water_queue.h identifies the two render contexts,
queue_arena.h validates each append, surface_limits.h bounds native preparation, and matrix_input.h checks the
inline VMatrix payload. test/review_test.cpp exercises those boundaries. The standalone batch file prints the
supported package build command.
