# ARC9 gun screens while aiming (2026-12-10)

The coordinating session's QoL round of 2026-12-10 tested the user's ARC9 loadout under RTX (ARC9 Gunsmith
Reloaded's `arc9_go_mp5` with a Barska red dot and ARC9's Basic Clock charm, `charm_gs_clock`) and saw the clock twice
while aiming: once on the gun, once beside it, larger and lower down. At the hip the two coincided. It was the same with
that round's view-model pass on and off, so the QoL round left it to this side session: find out why the gun's own
screen shows the time under RTX now (R24 had it black), whether the companion's 2D copy is still needed for ARC9's gun
screens, and then either project the copy with the camera ARC9 draws with or leave it out where the 3D screen shows.

Branch `claude/elastic-wilbur-1c4bbe` from `main` `c0ce28c0`. Package only: the companion's
`nativeloader_toolgun.lua` and the RTX fixes' `cl_arc9.lua`.
[ADR 0386](../decisions/0386-arc9-gun-screens-redrawn-with-arc9s-own-camera.md). Merged into `main` and published on 2026-12-11 at the user's word
("please merge everything that does not require a loader update").

## What was wrong

- **The copy used the engine's camera; ARC9 draws with its own.** R24 (ADR 0135) gave ARC9's gun screens to the
  companion's toolgun screen redraw, which poses the screen's mesh at `PostDrawViewModel` and draws it as 2D triangles
  in `HUDPaint`, projected with the frame's view and its view model field of view. ARC9 draws its view model inside
  `cam.Start3D(EyePos(), EyeAngles(), self:WidescreenFix(vmfov), ...)` (`cl_vm.lua`), a field of view of its own that
  does not follow the sight's zoom; the engine's view model field of view does (Source:
  `fovViewmodel = GetViewModelFOV() - (default_fov - fov)`). Measured at 1920 x 1080, 16:9 degrees:

  | | The view | Its view model | ARC9's `ViewModelFOV` | ARC9's camera |
  |---|---|---|---|---|
  | At the hip | 91.31 | 75.18 | 60 | 75.18 |
  | Aimed (Barska) | 80.93 | 59.28 | 56 | 70.67 |

  Aimed, the copy came out 1.25 times too large and 1.24 times too far from the middle: tan(70.67/2) / tan(59.28/2) =
  1.246. In 4:3 degrees the engine's 46.22 is ARC9's 56 less the zoom 75 - 65.22 = 9.78, Source's rule exactly.
- **Why the gun's own screen shows the time.** ARC9 draws the text into the render target `arc9_gunscreen` in the
  charm's `DrawFunc`, during the view model pass. Runtime patch 0034 (2026-11-06) has the RTX runtime rasterize every
  draw into an offscreen target whatever the frame's path tracing does (before it, R4 had 2D drawn into a target from
  inside the 3D scene leave it black), a render target has a texture hash the path tracer samples, and since R25
  (ADR 0136) ARC9's gun is path traced with the ARC9 patch drawing the screen part with ARC9's screen material. R24's
  "black in the path-traced image" is not in its runs: R24 saw the screen black while its material did not reach the
  image at all (a client-side model's sub-material, ADR 0135), and with the material drawn only with the copy over it,
  which at the hip coincides with it.
- **Is the copy still needed?** Yes. The screen's material is `UnlitGeneric`, lit by the scene like any surface (R20-T
  saw the toolgun's screen nearly black at night for the same reason). The brightest text pixels (99.5th percentile of
  luminance, 0-255) with the copy off: 128 aimed and 88 at the hip by day, 36 and 30 at midnight, where the clock can
  barely be read. The copy's: 255 in all four.

## The fix

- **The companion** (`nativeloader_toolgun.lua`): an item a screen provider returns may name the camera its model was
  drawn with, `origin`, `angles` and `fov` (horizontal degrees, as `cam.Start3D` takes them); each captured screen
  keeps its camera and `HUDPaint` projects it with that. What is missing or unusable (a field of view outside 0-180,
  not a Vector, not an Angle) comes from the view, as before; the toolgun's own screen keeps the view's camera.
  `nativeloader_toolgun_status` prints each screen's field of view.
- **The ARC9 patch** (`cl_arc9.lua`): its gun screen provider names ARC9's camera, `EyePos()`, `EyeAngles()` and
  `weapon:WidescreenFix(weapon.ViewModelFOV)`, the recipe R25's lens copy already projects with; none under ARC9's bench
  gun mode (`arc9_dev_benchgun`) or without a usable field of view. The provider is on the patch module
  (`RTXPatcher.ARC9.ScreenProvider`) for tests. The header's point 3 says what the path-traced screen shows now. The
  file is re-imported into `packages/fixes/files.json`.

## Tests

- **Offline**: `test_toolgun_screen.py` gains `provider_camera` (a provider's origin, angles facing +y and 60 degrees,
  against hand-computed coordinates at two output sizes), `mixed_cameras` (the toolgun with the view's camera and a
  provider's screen with its own in one frame) and `provider_bad_camera` (unusable values fall back to the view);
  `test_arc9_patch.py` gains `screen-camera` (ARC9's camera on every screen of the weapon, none in the cases above, the
  screens still provided). Against `main`'s two files the new scenarios fail (`provider_camera`, `mixed_cameras`:
  projected with the view's camera; `screen-camera`: no provider on the module); with the branch's they pass, as do all
  35 ARC9 tests.
- **In the game**: one session in a copy of the public build 27128702 (the user's current build), the published package
  `0.0.0-dev.20261209041908+369e666c` (`main`'s packaged content) with the branch's two files loaded over it by a
  temporary add-on (the patch's copy included at autorun before ARC9's weapons exist, so the patcher applied the
  branch's spec; the redraw at `InitPostEntity`, replacing the deployed hooks by name). gm_construct, the MP5 with the
  clock (attached by the probe: the QoL round's last run had detached it in the copy's ARC9 autosave). By day and at the
  RTX sky's midnight, at the hip and aimed: with the copy (one clock on the gun's screen), without it (the path-traced
  screen alone) and with the provider's camera taken off again (the old projection: two clocks, reproduced in the same
  session); then the toolgun (its screen shows as before). With ARC9's camera the copy's text lies on the path-traced
  text within 2-5 pixels, the gun's idle sway between two separate shots. The driver held `out/r10/poc.lock`, backed up
  and restored the copy's `config.json`, `client.vdf`, `server.vdf` and the MP5's ARC9 autosave, and removed its add-ons
  and junctions; the game ended with the field's own `config.cfg` (`poc_session.py`). The user's field game was running
  meanwhile and was left alone.
- **The gate**: `tools\test.ps1 -Config Release` passed at `3981ac0a` from a short-path worktree (repo conventions, 64
  of 64 C++ tests, 2,754 Python tests with 15 skipped); the next commit changed only ADR 0135's status line.
- Evidence (git-ignored, in this branch's worktree): `out/gscam/evidence/gsA` (eleven shots, the console with the
  measured fields of view), `out/gscam/evidence/gsA-aimed-crops.png` (the aimed crops side by side), the probe
  `out/gscam/probe_gscam.lua` and the driver `out/gscam/poc_gscam.py`.

## Not tested

- The sight's transition frame by frame (the camera is the pass's own, so the copy follows it); other ARC9 weapons and
  the Kill Counter (the same charm model and provider); multiplayer; DLSS frame generation (the copy is HUD, as for the
  toolgun); the x86-64 branch (Lua only, no engine-specific code).
- A package built from the branch: the change is two Lua files; the session loaded exactly those over the published
  package.

## Left for the merge

- Done on 2026-12-11: the user's word to merge, the merge with the QoL branch and `AGENTS.md`'s status line.
- ADR numbers: 0379 is the Proton branch's, 0380-0385 the QoL branch's; this one is 0386.
