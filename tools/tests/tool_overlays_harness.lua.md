# tool_overlays_harness.lua

The LuaJIT harness of [`test_tool_overlays.py`](test_tool_overlays.py.md) (GitHub issues 27 and 29,
[ADR 0375](../../docs/decisions/0375-tool-overlays-drawn-over-the-path-traced-picture.md)). It loads the companion's
`nativeloader_tool_overlays.lua` with stand-ins for GMod's hook library (`hook.Add`, `Remove`, `GetTable`), convars
(`cl_drawhud`, `ragdollmover_disc_old`), timers, `ents.GetAll`, `FrameNumber`, `LocalPlayer`, `NativeLoaderRTXStart`
and `EyePos`/`EyeAngles`/`EyeVector`, which answer a view other than the main one, as GMod's did after the HUD in
the PoC. GMod's widget pass is a function that records the view it saw.

```powershell
luajit tools\tests\tool_overlays_harness.lua companion\nativeloader\lua\autorun\client\nativeloader_tool_overlays.lua widgets
```

| Scenario | Checks |
|---|---|
| `widgets` | `PreRender` takes the pass out of `PostDrawEffects`; it draws in `PostDrawHUD` only, once a frame, also after `widget.lua` adds it again |
| `hidden_hud` | With `cl_drawhud` 0 the pass is back in `PostDrawEffects`; with the HUD back it moves again |
| `main_view` | The pass sees `RenderScene`'s origin and angles (and `EyeVector`); the globals are restored after it and after an error; a frame without a main view uses GMod's |
| `released` | The last widget removed lets the pass go; another widget or a removed prop keeps it |
| `discs` | `ragdollmover_disc_old` turns 1 only when it exists, is 0 and Ragdoll Mover's gizmo exists; back to 0 at `ShutDown`; a player's 1 is never written; with the gizmo gone it stays 1 |
| `not_rtx` | Nothing loads, nothing moves, in a start without RTX |

**Arguments:** the companion file and a scenario. **Output:** `PASS <scenario>`; an error and a non-zero exit
otherwise. **Writes:** nothing.
