# cl_main.lua

Part of the RTX fixes, under the same licence as the rest of this part. The remaster of `gm_poolrooms`, included by
`lua/autorun/poolrooms_rtx.lua` on that map only and started three seconds after it. It has

- the map's Remix settings (`sh_config.lua`: its own haze, the game's lights ignored) and 116 lights made through the
  Remix API (`cl_lights_data.lua`); the settings go out again after 20, 40 and 60 seconds, once other RTX add-ons have
  set theirs, and the player's own come back with the end of the map. The haze is left alone where the player chose
  **Remix fog near you** for the companion's Enhanced sky: that gives Remix's fog a colour measured over kilometres, and
  this map's ten metres would make thick fog of it,
- emissive ceiling panels for the north hall, the curved tiles with a mapping of their own in place of the map's
  (`data_static/poolrooms_rtx/stretchy_mesh.txt`), and caustics over the pool floors while RTX Water makes waves
  (`caustic_mesh.txt`),
- tag textures for the map's openings, and for its water where RTX Water is missing, so that the Remix mod
  `rtx-remix/mods/gm_poolrooms_rtx` finds them, and the map's fake light shafts hidden.

The moving light on a floor follows the water above it. With RTX Water's body rules, the remaster waits for discovery
and makes no caustic mesh when all the pools stay flat. For mixed water it looks up the first water face over each
floor cell's centre and keeps the cells under moving water. It uses the entire mesh if no pool is protected or if
the water add-on only knows the global wave setting. `RTXWater_StateChanged` and `RTXWater_PoolRulesChanged` check
the selection again. A repeated setting leaves the mesh in place.

All but the settings and the lights stands in for the map under path tracing only. With the RTX path tracing box off
(`NativeLoaderRasterActive`; the companion's `nativeloader_renderer.lua`) Source's own shaders light the map's tiles,
openings and shafts as its author made them. `NativeLoaderRendererChanged(false)` therefore takes the draw hooks away,
puts the textures back, shows the shafts and stops the five-second maintenance.

The curved tiles follow a moment later. Source draws its first picture, the one that stands while its own shaders are
loaded, with the fixed-function ones. They ignore the map's `$seamless_scale` as Remix does, and most of those tiles
would be four or seventeen times too large. The stand-in stays until the map's material has been loaded anew without the
no-draw flag, which the first picture of Source's own shaders already sees. Where the engine guard cannot change the
shaders (a DirectX level below 90, or a game update it does not know) the stand-in stays for the whole visit, also on a
map that starts in Source. With Source's own shaders nothing of this file is drawn or runs from frame to frame.

`NativeLoaderRendererChanged(true)` comes when the path tracer's materials have been loaded anew. Everything is set again
in that call, for light shafts that came meanwhile too. The meshes are kept over a visit to Source, some 1 MB for the
tiles and 2 MB for the caustics; a map that starts in Source makes them with the first traced view. The lights and the
settings stay with Remix, and only the path tracer uses them. A visit sends no setting: what the player has chosen since
the map's first minute, such as a weather or a fog preset, stays as it is.

A guest of a host with this add-on runs the host's copy and then the copy of its own package. Both share `PoolRTX`; if the
host's has already started, the own one takes it down before it starts.

**Interface:** the global `PoolRTX`; `PoolRTX.traced` says which of the two looks the map has. **Side effects:** Remix
options and lights, flags and textures of map materials, `SetNoDraw` on the client's light shafts, client hooks and
timers named `PoolRTX_*`. No material is written once the map unloads. No files written, no commands, no exit code.
The switch is tested by the RTX package's `tools/tests/test_poolrooms_renderer.py`.
