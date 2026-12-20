# test_rtx_water_large.py

RTX Water on maps with a whole sea of water ([ADR 0396](../../docs/decisions/0396-rtx-water-takes-a-maps-whole-sea.md)):
gm_thermae (Workshop 3855408641) has 379,624 tiles of water on three planes, the native core refused anything over
8,192 and the water fell back to Lua's ring ripples, after Lua had built every tile (360-525 MB of Lua memory, 1.2 s a
start).

```powershell
python -I -m unittest discover -s tools\tests -p "test_rtx_water_large.py"
```

- `LargeWaterTests` runs [`rtx_water_large_harness.lua`](rtx_water_large_harness.lua.md) under LuaJIT (skipped
  without it): a gm_thermae-like sea found without tiles, with which water lies under a point and where a ray meets
  it answered from the faces; a pool's tiles built when Lua draws it; a core with `RTXWaterNative.MaxTiles` sent the
  whole sea, an older core no more than 8,192 tiles; without a core, a whole sea left to the map's own faces.
- `LargeWaterRecordTests`: `tools/ci/pins.json` lists `rtxwater-large-water.patch` right after the fine-detail patch (ADR 0440's camera patch follows it), both module builds in
  `rtxwater/engine-lines/builds.json` name the four patches and the pinned tree, the patch has the shared all-water
  mask, the walls built per tile and `MaxTiles`, and the shipped Lua reads `MaxTiles` and builds tiles on demand.

**Inputs:** RTX Water's Lua in `packages/fixes`, the patch, the pins and the build record. **Writes:** nothing.
**Exit:** unittest's.
