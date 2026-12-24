# toolgun_screen_harness.lua

Runs the shipped screen redraw with generated mesh/bone fixtures and mocked GMod rendering APIs.
Arguments: companion Lua path, scenario. Checks weighted pose-to-bone transforms, the projection of
each screen vertex with the view model field of view (against hand-computed coordinates), UVs carried
to the 2D triangles (2 mesh triangles x 64), the current live texture, no original-material edits,
unsupported views, a screen behind the camera, stale frames, resize, and that one drawing failure is
reported once and recovers when the ConVar is toggled. The mocked `render` offers no render targets,
cameras, overrides or depth, so any such call fails the run: the redraw must stay a 2D HUD draw. Writes
no files, launches no game and sends no network requests. Exit 0/PASS or nonzero/assertion failure.

`provider` (R24) leaves a screen provider in a `NativeLoaderScreens` table before the file runs (as the RTX fixes'
ARC9 patch can) and draws another weapon's screen from it; `provider_failure` registers providers whose screen test,
texture callback or provider itself fails, or that return a number for a texture: the toolgun's screen still draws
once and nothing is reported or turned off.

The camera a provider names ([ADR 0386](../../docs/decisions/0386-arc9-gun-screens-redrawn-with-arc9s-own-camera.md)):
`provider_camera` gives the item its own origin, angles (facing +y) and a 60-degree field of view, and checks the
projection against hand-computed coordinates at two output sizes; `mixed_cameras` draws the toolgun's screen with the
view's camera and a provider's with its own in one frame; `provider_bad_camera` gives fields of view of 0, NaN, 180 and
a string, an origin that is a string and angles that are a number: each screen is drawn with the view's camera and
nothing is reported. The mocks add `isvector` and `isangle`.

`hud_first` / `hud_after_ui` model the runtime's orthographic UI injection boundary. Before injection,
an opaque depth-writing material enters the lit scene; after injection, the same draw accidentally
rasterizes. Both orders must draw every screen triangle in the raster HUD. This is a CPU contract
fixture, supplemented by R20-T's actual 4K noon/night and HUD-order captures; it does not simulate a GPU.

The mocked `mesh` takes one mesh of triangles at a time and checks that it ends with the vertices it was begun for; a
failure in the middle of one must not leave it open.
The normal scenarios also check that a frame draws one mesh, that the texture is set again only when the material does
not have it (after a reload it does not), and that a capture which gives up halfway leaves the frame's earlier one alone.
