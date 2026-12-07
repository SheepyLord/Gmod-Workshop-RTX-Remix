# 0375. Tool overlays drawn over the path-traced picture

- Status: Accepted 2026-12-07, for GitHub issues 27 ("Ragdoll mover and edit bones is not interactable due to
  misrendering of in world UI elements", a player's report) and 29 ("Hotloader Model lacks exposed methods to
  perform bone manipulation", the user's own issue: Edit Bones' overlay, and Ragdoll Mover on Model Hotloader
  characters).
- Narrows [ADR 0279](0279-omit-unsupported-draws-and-protect-the-rtx-sky.md) for one add-on: Ragdoll
  Mover's shader discs are not drawn by the guard either; the add-on's own plain discs are used instead.

## Context

Reproduced in the PoC under RTX (runs 01-06, [report](../handover/qol-issues-26-32-report.md)), with two frozen
citizen ragdolls and Ragdoll Mover from the user's Workshop folder:

- **GMod's widgets** (Edit Bones' bones, its move and scale arrows and rotation discs; any add-on's widget
  entities) are drawn from `PostDrawEffects` (`includes/modules/widget.lua`, `RenderWidgets`), inside the 3D scene
  the path tracer takes. Edit Bones' move arrows did not draw at all. Drawn from `PostDrawHUD` instead, after the
  path-traced picture is composed, the arrows appeared and the rest looked as without RTX.
- After the HUD, `EyePos()` and `EyeAngles()` can answer another view than the player's: in one run the whole
  overlay sat 14 degrees of pitch low. `RenderWidgets` and the widgets read them.
- **Ragdoll Mover's rotation discs** use a `screenspace_general` material with its own vertex and pixel shaders
  (`ragdollmover/disc*.vmt`). Under RTX the game reports "unknown shader screenspace_general", the render guard leaves
  the binding out (ADR 0086, ADR 0279), so the discs were invisible though still there to click. With the guard off
  they drew as white outlines. Ragdoll Mover has its own earlier drawing, `ragdollmover_disc_old 1`, quads with a
  plain `UnlitGeneric` material; it draws correctly under RTX. Its arrows, already plain, drew correctly.
- **Model Hotloader characters** (issue 29's second point), measured with the Hotloader's native alignment probe on
  the PoC's imported character: Ragdoll Mover selects the character's carrier ragdoll and its gizmo sits on it; Edit
  Bones' bones lie on the body; a rotation of a carrier bone that is not a physics bone (the right hand's fingers)
  moves the character's mesh with it exactly (carrier and mesh bones 0.00 units apart after a 2-unit move). A bone's
  **scale** does not reach the mesh: the native presentation keeps rotation and translation only
  (`CapturePresentationBones` normalizes the columns, the pose is a `btTransform`). The character's own bones beyond
  the carrier's 58 ValveBiped bones (hair, skirt, accessories, driven by the MMD physics) are not Source bones, so no
  bone tool sees them.

## Decision

A companion client file, `lua/autorun/client/nativeloader_tool_overlays.lua`, in RTX starts only (ADR 0206):

1. Each frame, `PreRender` takes `RenderWidgets` out of `PostDrawEffects` (widget.lua adds it again whenever a
   widget is created) and `PostDrawHUD` runs it over the finished picture. While it draws, `EyePos`, `EyeAngles` and
   `EyeVector` answer the main view `RenderScene` gave that frame, and are restored after it, also after an error; a
   frame whose `RenderScene` the companion did not see draws with what GMod gives. With `cl_drawhud 0` the game
   draws no HUD, so the pass goes back to `PostDrawEffects`. The pass is let go with the last widget entity.
   Widgets take the mouse as before: their hit tests are traces, not drawing.
2. Ragdoll Mover (Workshop 104575630) uses its plain discs in RTX sessions: once its gizmo exists (its change
   callback reads it), a `ragdollmover_disc_old` of 0 is set to 1 for the session and put back at `ShutDown` while
   the gizmo is still there for that callback. A player's own 1 is never written. Without RTX nothing changes.
3. The Model Hotloader is left as it is in this round: rotations already reach the character; bone scale and the
   character's own bones need a change to its natives (the presentation path and the carrier's skeleton), proposed
   as a separate task.

## Consequences

- Edit Bones and every widget-based tool draw over the scene as without RTX; they are not lit, shadowed or hidden by
  the path tracer. With the HUD hidden under RTX they are drawn in the scene again, as before this change.
- Ragdoll Mover's discs under RTX look like its pre-3.4.5 discs. A session that ends without the gizmo leaves the
  setting at 1, which also draws without RTX.
- Ragdoll Mover's skeleton lines are `surface.DrawLine`, one pixel wide at the window's resolution with or without
  RTX; nothing in the package changes them.
- Tests: `tools/tests/test_tool_overlays.py` with `tool_overlays_harness.lua`, and PoC runs 02-06.
