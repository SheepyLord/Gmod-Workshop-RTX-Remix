# rtx_water_large_harness.lua

The LuaJIT harness of [`test_rtx_water_large.py`](test_rtx_water_large.py.md)
([ADR 0396](../../docs/decisions/0396-rtx-water-takes-a-maps-whole-sea.md)). It runs RTX Water's shipped
`cl_data.lua`, `cl_core.lua`, `cl_surface.lua` and `cl_native.lua` with GMod stood in: the world's water faces
(`GetBrushSurfaces`, wound clockwise from above as the engine gives the top of the water), convars, hooks and a
stand-in `RTXWaterNative` with or without `MaxTiles`.

```powershell
luajit tools\tests\rtx_water_large_harness.lua packages\fixes\garrysmod\garrysmod\addons\rtx_water\lua\rtx_water discover
```

| Scenario | Checks |
|---|---|
| `discover` | gm_thermae's two seas in faces of 2048 units: found in under a second without tiles, their count estimated from the area, too many for Lua meshes; `S.PlaneAt` and `S.RayHit` answer from the faces (in the sea, past its edge, a ray into it and one away) |
| `small` | A pool of two faces (one on the grid, one off it): its tiles built on demand, 90 of them, 72 whole; built once |
| `native_large` | A core with `MaxTiles` gets both planes and every face; each plane keeps its index for impulses |
| `native_old_core` | A core without `MaxTiles` is refused the sea ("native water tile limit"), as before |
| `no_core` | Without a core the sea keeps the map's faces (no mesh, no waves from bodies); with one, the core's surface |

**Arguments:** the `lua/rtx_water` folder and a scenario. **Output:** `PASS <scenario>`; an error and a non-zero
exit otherwise. **Writes:** nothing.
