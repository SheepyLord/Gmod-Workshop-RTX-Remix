# test_view_model_pass.py

Path tracing through the view models ([ADR 0385](../../docs/decisions/0385-path-tracing-through-the-view-models.md)),
add-ons' 2D in the 3D skybox pass and the scene's composite ([ADR 0431](../../docs/decisions/0431-ui-drawn-in-the-3d-scene-keeps-path-tracing.md)):
the companion's [nativeloader_view_model_pass.lua](../../companion/nativeloader/lua/autorun/client/nativeloader_view_model_pass.lua.md).

```powershell
python -I -m pytest tools\tests\test_view_model_pass.py -q
```

| Test | What |
|---|---|
| `ViewModelPassSourceTests` | The render guard lists the file as the package's own, has `state.WouldRefuse` and runs `state.BeforeEvent` in its dispatcher with the event's arguments; the file runs only in RTX starts; its three pass-through calls are tail calls (`return fn(...)`), so the guard still names the add-on that called |
| `ViewModelPassTests` | One test per scenario of [view_model_pass_harness.lua](view_model_pass_harness.lua.md) under LuaJIT |

Reads only repository files; no game or network. A missing LuaJIT skips `ViewModelPassTests` (reported). A failed
harness assertion fails its test with the harness's message.
