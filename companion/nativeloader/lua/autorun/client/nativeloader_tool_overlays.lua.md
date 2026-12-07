# nativeloader_tool_overlays.lua

Tool overlays in the world under RTX: GitHub issues 27 and 29,
[ADR 0375](../../../../../docs/decisions/0375-tool-overlays-drawn-over-the-path-traced-picture.md). Client autorun of the
companion; it loads only in a start where this machine's loader activated RTX (`NativeLoaderRTXStart`, ADR 0206).

**GMod's widgets after the HUD.** GMod draws its widgets (Edit Bones' bones, its move and scale arrows and rotation
discs, and every add-on's widget entities) from `PostDrawEffects` (`includes/modules/widget.lua`, `RenderWidgets`),
inside the 3D scene the path tracer takes. In the PoC under RTX Edit Bones' move arrows did not draw at all. Each
frame `PreRender` takes `PostDrawEffects.RenderWidgets` out (widget.lua adds it again whenever a widget is created)
and `PostDrawHUD` runs it over the finished picture, as in a game without RTX; the widgets take the mouse as before.
After the HUD, `EyePos()` and `EyeAngles()` can answer another view than the player's (measured: the overlay
14 degrees of pitch off), so while the pass draws they, and `EyeVector()`, answer the main view `RenderScene` gave
that frame. With `cl_drawhud 0` the game draws no HUD and the pass goes back to `PostDrawEffects`. The pass is let go
when the last widget entity is removed.

**Ragdoll Mover's rotation discs.** Ragdoll Mover (Workshop 104575630) draws them with a `screenspace_general`
material and shaders of its own. Under RTX the game reports that shader as unknown, the render guard leaves the
binding out (ADR 0279), and drawn anyway they came out as white outlines. Its own earlier drawing,
`ragdollmover_disc_old 1`, uses a plain material and draws correctly. Once a second the file checks for the tool's
gizmo (its change callback reads it); when the setting is 0 it sets 1 for the session and puts 0 back at `ShutDown`
while the gizmo is there for that callback. A player's own 1 is never written.

| Name | What |
|---|---|
| `NativeLoaderToolOverlays.Place` | `PreRender`: move or return the widget pass |
| `NativeLoaderToolOverlays.Scene` | `RenderScene`: the main view's origin, angles and FOV for the frame |
| `NativeLoaderToolOverlays.Draw` | `PostDrawHUD`: the pass with the main view |
| `NativeLoaderToolOverlays.Removed` | `EntityRemoved`: let the pass go with the last widget |
| `NativeLoaderToolOverlays.Discs` | the check for Ragdoll Mover's setting (timer `NativeLoaderToolOverlays.Discs`) |
| `NativeLoaderToolOverlays.ShutDown` | `ShutDown`: Ragdoll Mover's setting put back |

No console commands, no settings of its own. Tests: [test_tool_overlays.py](../../../../../tools/tests/test_tool_overlays.py.md).
