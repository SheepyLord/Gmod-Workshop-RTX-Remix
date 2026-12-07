# test_tool_overlays.py

GitHub issues 27 and 29 ([ADR 0375](../../docs/decisions/0375-tool-overlays-drawn-over-the-path-traced-picture.md)):
the companion's [`nativeloader_tool_overlays.lua`](../../companion/nativeloader/lua/autorun/client/nativeloader_tool_overlays.lua.md)
draws GMod's widgets (Edit Bones and every add-on's widget entities) after the HUD in RTX sessions, from the main
view, and has Ragdoll Mover use its plain rotation discs for the session.

```powershell
python -I -m unittest discover -s tools\tests -p "test_tool_overlays.py"
```

- `ToolOverlaysTests` runs [`tool_overlays_harness.lua`](tool_overlays_harness.lua.md) under LuaJIT (skipped without
  it), one scenario a test: the widget pass leaves `PostDrawEffects` and draws once a frame in `PostDrawHUD`, also
  when `widget.lua` adds it again; it goes back while `cl_drawhud` is 0; it sees `RenderScene`'s origin and angles
  through `EyePos`, `EyeAngles` and `EyeVector`, which are restored after it, also after an error, and a frame
  without a main view draws with what GMod gives; it is let go with the last widget; Ragdoll Mover's
  `ragdollmover_disc_old` turns 1 only once the tool's gizmo exists and goes back to 0 at `ShutDown`, a player's own 1
  stays, and with the gizmo gone it stays 1; nothing loads in a start without RTX.
- `ToolOverlaysPackagingTests`: the render guard's bundled-Lua list names the file.

**Inputs:** the companion file and the guard. **Writes:** nothing. **Exit:** unittest's.
