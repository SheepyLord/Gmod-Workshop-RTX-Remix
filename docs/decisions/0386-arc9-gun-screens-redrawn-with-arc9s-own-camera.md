# 0386: ARC9's gun screens redrawn with ARC9's own camera

- Status: Accepted 2026-12-10 (on its branch, awaiting the user's word to merge)
- Context of the report: the coordinating session's QoL round of 2026-12-10 tested the user's ARC9 loadout under RTX
  (ARC9 Gunsmith Reloaded's `arc9_go_mp5` with ARC9's Basic Clock charm, `charm_gs_clock`): while aiming the clock showed twice, once on the gun and once beside it, larger
  and lower down. At the hip the two coincided. The same with that round's view-model pass on and off.
- Amends the last point of [ADR 0135](0135-view-model-materials-and-arc9.md) §2 ("Gun screens show a render target,
  black in the path-traced image"): the path-traced gun shows the target now; the 2D copy stays, with ARC9's camera.

## Context

- **What the companion draws.** R24 ([ADR 0135](0135-view-model-materials-and-arc9.md)) took ARC9's gun screens into
  the companion's toolgun screen redraw (`nativeloader_toolgun.lua`): at `PostDrawViewModel` it poses the screen's mesh
  with the charm's bones, and in `HUDPaint` it draws it as 2D triangles projected with the frame's view: its origin,
  angles and view model field of view (`render.GetViewSetup(true).fovviewmodel`). 2D draws are rasterized after
  Remix's upscaling, so the text stays sharp and keeps its own brightness.
- **ARC9 draws its gun with a camera of its own.** Its `PreDrawViewModel` (`weapons/arc9_base/cl_vm.lua`) starts
  `cam.Start3D(EyePos(), EyeAngles(), self:WidescreenFix(vmfov), nil, nil, nil, nil, 0.5, 10000)` with
  `vmfov = self:GetViewModelFOV()` (kept in `self.ViewModelFOV`), and its `PostDrawViewModel` ends it. ARC9's comment:
  the camera "doesn't inherit the zoomed world camera". While aiming ARC9 zooms the world (its `CalcView` divides the
  field of view by the sight's magnification), and Source takes that zoom off the view model's field of view too
  (Source SDK 2013's `CViewRender::SetUpViews`: `fovViewmodel = GetViewModelFOV() - (default_fov - fov)`). So at the
  hip the view's view model field of view and ARC9's agree, and while aiming the view's is narrower: the copy was
  projected larger and further from the middle of the screen than the gun's screen. Measured in a copy of the public
  build 27128702 at 1920 x 1080 with the MP5 and its Barska red dot (RESEARCH.md): at the hip both 75.18 degrees;
  aimed the view's 59.28 and ARC9's 70.67 (in 4:3 degrees, ARC9's 56 less the sight's zoom of 9.78 is the engine's
  46.22). The old copy was 1.25 times too large and too far out: tan(70.67/2) / tan(59.28/2) = 1.246. The companion's capture runs in a
  `PostDrawViewModel` hook, before the gamemode's `PostDrawViewModel` calls ARC9's, so ARC9's camera is still in place
  there. R25's lens copy in the ARC9 patch already projects with this camera (`EyePos()`, `EyeAngles()`,
  `WidescreenFix(weapon.ViewModelFOV)`), measured in the PoC.
- **Why the gun's own screen shows the time now.** ARC9 draws the clock's text into the render target `arc9_gunscreen`
  in the charm's `DrawFunc`, while it draws the gun. Since runtime patch 0034 (2026-11-06) the RTX runtime rasterizes
  every draw into an offscreen target whatever the frame's path tracing does (before it, 2D drawn into a target from
  inside the 3D scene left the target black: RESEARCH.md, R4), and a render target has a texture hash the path tracer
  samples. Since R25 ([ADR 0136](0136-arc9-scopes-path-traced.md)) ARC9's gun is path traced with the target's current
  picture on its screen (the ARC9 patch draws the screen part with ARC9's screen material through
  `render.MaterialOverrideByIndex`). R24's "black in the path-traced image" does not hold: R24 saw the screen black
  while its material did not reach the image at all (a client-side model's sub-material), and with the material drawn
  only with the copy over it, which at the hip coincides with it.
- **Is the copy still needed?** The screen's material is `UnlitGeneric`, which the path tracer lights like any surface
  (R20-T found the toolgun's screen nearly black at night for the same reason), and it is reconstructed over frames
  like the rest of the scene. Measured with the copy off (`nativeloader_weapon_screens 0`), the brightest text pixels
  of the path-traced screen reach 128 of 255 aimed and 88 at the hip by day, 36 and 30 at midnight (the RTX sky's),
  where the clock can barely be read; the copy's are 255 day and night.

## Decision

1. **A provider names the camera its model was drawn with.** An item a screen provider returns may carry `origin` (a
   Vector), `angles` (an Angle) and `fov` (the horizontal field of view in degrees, as `cam.Start3D` takes it). The
   companion projects that item's screen with them; whatever is missing or not a usable value (a field of view not
   between 0 and 180, an origin that is not a Vector, angles that are not an Angle) comes from the frame's view, as
   before. The toolgun's own screen keeps the view's camera. `nativeloader_toolgun_status` also prints each screen's
   field of view (`fov`).
2. **The ARC9 patch's gun screen provider names ARC9's camera**: `EyePos()`, `EyeAngles()` and
   `weapon:WidescreenFix(weapon.ViewModelFOV)`, as ARC9 started it for this pass, once for all the weapon's screens.
   None when ARC9 starts no camera of its own (`arc9_dev_benchgun`), has no field of view yet, or its widescreen fix
   fails or answers something unusable: the companion then projects as before. The provider is on the patch module
   (`RTXPatcher.ARC9.ScreenProvider`) for tests.
3. **The 2D copy stays** for ARC9's screens: it lies on the gun's own screen at the hip and while aiming, and keeps the
   text readable where the path-traced screen is dark or smeared.

## Consequences

- One clock (or kill counter) on the gun at the hip and while aiming, also during the sight's transition (the camera is
  this pass's). The copy is drawn over the path-traced screen; the two agree in place.
- As before, the copy has no depth test: a hand or a part that passes in front of the screen (a reload) is drawn under
  it. The copy is 2D in the HUD pass, so under DLSS frame generation it moves with the generated frames as the HUD
  does, not as the gun does.
- Another weapon base that draws its view model with a camera of its own can name it through its provider; one that
  does not keeps the view's camera.
- Tests: `test_toolgun_screen.py` (`provider_camera`, `mixed_cameras`, `provider_bad_camera`) and `test_arc9_patch.py`
  (`screen-camera`); one game session in the public build's copy with this branch's two files over the published
  package, by day and at midnight, the old projection taken back for a before in the same session
  ([report](../handover/arc9-gun-screen-camera-report.md)).

## Alternatives considered

- **Leave the copy out where the 3D screen shows.** The path-traced screen is in the right place, but lit by the
  scene: grey by day and barely readable at night (above). The copy keeps the readability R24 wanted.
- **Project with `Vector:ToScreen()` at capture time,** inside ARC9's camera. It would follow any weapon base's camera
  without a provider's help, but whether `ToScreen` answers the Lua camera or the engine's view inside the view model
  pass is not documented; the camera ARC9 uses is known and R25's lens copy already relies on it.
- **Read the zoom off the view's field of view in the companion** (add back `default_fov - fov`). That would undo
  Source's rule for every weapon, also for those that follow it, and would still miss ARC9's own `arc9_fov` and its
  sight-specific view model field of view.
