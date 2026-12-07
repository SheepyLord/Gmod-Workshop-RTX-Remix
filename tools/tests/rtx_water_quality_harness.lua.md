# rtx_water_quality_harness.lua

The LuaJIT harness of [`test_rtx_water_quality.py`](test_rtx_water_quality.py.md) (GitHub issue 32,
[ADR 0374](../../docs/decisions/0374-rtx-water-high-by-default-and-an-ultra-quality.md)). It runs RTX Water's shipped
`cl_data.lua`, `cl_core.lua` and `cl_ripples.lua` with GMod stood in (convars with saved values per scenario, time,
frames, the view) and a stand-in native core that records `SetWaves` and `Update` calls and can report a
`MaxDetail` or none (an older core). The surface, splashes and bodies are stubs: only quality, rate, defaults and
what reaches the core are checked.

```powershell
luajit tools\tests\rtx_water_quality_harness.lua packages\fixes\garrysmod\garrysmod\addons\rtx_water\lua\rtx_water ultra
```

| Scenario | Checks |
|---|---|
| `defaults` | The settings' defaults are 3 and 60; 4 resolves; the first start records `rtx_water_defaults` |
| `old_defaults` | Saved 2 and 30 become 3 and 60 once; a later 2 stays |
| `chosen` | Saved 1 and 45 stay |
| `ultra` | With `MaxDetail` 32: `SetWaves` gets `step` 1/120; `Update` every frame at 144 frames a second with 32 nodes, near 1400, far 3200 and a budget within the core's 150,000 |
| `ultra_old_core` | Without `MaxDetail`: no `step`, 16 nodes, far 3200 |
| `high` | With `MaxDetail` 32: `step` 1/60, 16 nodes, near 900, far 2200, 58-61 updates in 144 frames a second |
| `lua_path` | Without the core: Ultra is 16 cells out to 3200, High out to 2200 |

**Arguments:** the `lua/rtx_water` folder and a scenario. **Output:** `PASS <scenario>`; an error and a non-zero
exit otherwise. **Writes:** nothing.
