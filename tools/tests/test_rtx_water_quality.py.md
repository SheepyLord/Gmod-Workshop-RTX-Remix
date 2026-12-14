# test_rtx_water_quality.py

GitHub issue 32 ([ADR 0374](../../docs/decisions/0374-rtx-water-high-by-default-and-an-ultra-quality.md)): RTX
Water's **Simulation quality** (`rtx_water_interaction_quality`) is High by default with 60 wave updates a second,
a game that kept the old defaults (Medium, 30) moves once, and a fourth level, Ultra, draws the surface between the
native core's simulation nodes (32 a tile side), simulated 120 times a second and updated every frame, out to
farther water.

```powershell
python -I -m unittest discover -s tools\tests -p "test_rtx_water_quality.py"
```

- `WaterQualityTests` runs [`rtx_water_quality_harness.lua`](rtx_water_quality_harness.lua.md) under LuaJIT
  (skipped without it): the defaults and their one-time move, a player's own choice kept, Ultra on a core with
  `RTXWaterNative.MaxDetail` 32 (32 nodes, a 1/120 s step, every frame, a vertex budget within the core's 150,000),
  Ultra on an older core (16 nodes, no step sent), High's 60 updates a second at 144 frames a second, and the Lua
  path's Ultra.
- `WaterQualityRecordTests`: `tools/ci/pins.json` lists `rtxwater-fine-detail.patch` third (ADR 0396's large-water
  patch follows it) and both module builds in
  `rtxwater/engine-lines/builds.json` name the patches and the pinned tree; the menu offers Ultra under
  Simulation quality.

**Inputs:** RTX Water's Lua in `packages/fixes`, the pins and the build record. **Writes:** nothing.
**Exit:** unittest's.
