# GitHub issue 46's follow-up: the sky from under RTX Water (2026-12-20)

The user's request: "Further investigate and address" the reporter's follow-up on GitHub issue 46, with their own
confirmation that the view up from under the water is wrong, "when looking up in water (to mesh or sky)". Decision:
[ADR 0440](../decisions/0440-rtx-waters-camera-starts-in-the-water-under-the-surface.md). Package only.

## What the reporter saw

After the update of 2026-12-20 (ADRs 0429, 0430) the reporter (an RTX 5070 Ti) found the water right, and two other
things: the sky black when seen from under the water, and a short glitch when a prop is spawned. The user answered the
second on the issue (texture loading: a newly spawned prop draws with a placeholder until its textures stream in). In the
first screenshot, taken in gm_construct's lake, the city beyond the lake shows through the surface tinted deep blue and
the sky over it is black.

## The cause

The runtime traces every camera ray as starting in air unless the camera is given a medium, and flips a ray's medium at
each pass through a volumetric translucent surface (RESEARCH.md, "The view from under RTX Water and the runtime's camera
medium"). RTX Water's surface faces up. From below, the first crossing was taken for a way into the water: no Snell's
window, no total internal reflection, and everything past the surface attenuated as if seen through water, by RTX
Water's colour over its clarity distance. Far geometry came out blue and the sky, at infinite distance, black.

The fix existed. The RTX fixes fork's `a7a2de7` (2026-10-26) made RTX Water's native core Version 5 with
`SetCameraInWater`, which gives Remix the water material as the camera's medium (`SetCameraMediumMaterial`), and the
packaged Lua has called it since, when the core has it. In R16 (2026-11-04) the package's native build was pinned to
Version 4, the bytes shipped then (`tools/ci/pins.json`, `rtxwater_why`: "a behaviour change"), and the four RTX Water
patches since were written on Version 4. The shipped core never had the function.

## The change

- `packages/fixes/licenses/oversized-skinning/rtxwater/rtxwater-camera-medium.patch`, the fifth entry of
  `fixes.rtxwater_patches` (`source/rtx_water` `1c10a376`): Version 5's change carried onto the patched Version 4. The
  medium call goes to the render thread with the material's jobs (so `destroyAll` drops it with a material that never
  reached that thread), is sent again every frame, is cleared when the view leaves the water and before the material
  goes; `Stats().cameraInWater`; `Version` 5.
- Built with `tools\ci\build_modules.ps1 -Only rtxwater,rtxwater-classic` (under a `subst` drive, from the x86-64 SDK
  and premake of an earlier build): `gmcl_rtxwater_win64.dll` 314,368 bytes, SHA-256 `c20c38ab...`;
  `gmcl_rtxwaterMain_win64.dll` 314,368 bytes, `f7ffe618...`; imported into the fixes part, `engine-lines/builds.json`
  and `Source.md` updated (the delivery records also name the fixes tree they were built on, `e3480b60`).
- `cl_native.lua`: `rtx_water_underwater_camera` (client, saved, default 1); 0 leaves the camera in air, the view before.
- Tests: `tools/tests/test_rtx_water_underwater.py` with its LuaJIT harness (seven scenarios) and record checks;
  `test_rtx_water_large.py` no longer requires its patch to be the last. With `NL_FIXES_BUILT` and `NL_FIXES_CLONE` set
  (the debug modules built into the same output too), the engine-line suite opened both new modules on synthetic engines
  of both lines and found their records equal to the pins: 65 tests, 4 skipped.

## In the game

Three launches in the copy of the public build, gm_construct, the camera placed by a `CalcView` hook over the lake's
largest face (one plane at z -160, 672 units deep, the camera 160 units under), the sky at noon, each view with the
setting on and off in the same launch; no Lua error in any.

| View | With the camera in the water | Before (setting 0) |
|---|---|---|
| Up, 70 degrees | the sky and clouds through the surface; mean colour (119, 151, 171) | black; (2, 3, 4) |
| Up, 35 degrees | Snell's window at the top, the lake's walls mirrored below its edge | black sky, the walls seen straight through |
| Straight up | the sky, the Sun and the clouds | black |
| A wall 80 units away | crisp, tinted by the water | the wall as in air |
| A wall 300 units away | faint in water of clarity 150 (red 4.9 against 80), clearer at 600 (red 36) | the wall as in air |
| Level, 800+ units | one flat colour (standard deviation 8-10 against 47-50), the same with `rtx.volumetrics.enable` off | the walls as in air |
| From above, 35 degrees down | unchanged: 1.5, 1.1, 1.0 of 255 from the other setting | |

The far view is the runtime's own rendering of a camera in water: every path in the water is absorbed and what light
remains is the water's colour, which is how other RTX Remix games show the view under water. Clearer water types see
farther. Launches 1 and 2 ran with RTX Water settings the copy had saved from an earlier test (`rtx_water_custom 1`,
clarity 150, refractive index 1.099); launch 3 measured the lake's own type too.

Found on the way, not this change's: the Enhanced sky's clouds show a starburst of streaks centred on the zenith wherever
the sky is reflected or refracted, in calm water from above looking straight down (camera in air) as well as from below
looking straight up.

## Before the push

The Release gate on the branch (64 CTest tests, 3,046 Python tests); the package
`0.0.0-dev.20261220214646+d24e8e61` and its 2,463 unpacked files clean in Windows Defender; the same probe in the dev
build's copy (`gmcl_rtxwaterMain`, the sky looking up (119, 151, 171) against (2, 3, 4), no Lua error, the copy
verified against its manifests after the uninstall, 2,861 files) and in the x86-64 copy (`gmcl_rtxwater`, (95, 134,
161) against (2, 3, 4), no Lua error).

## Limits

- The medium follows the engine's answer for the view origin (water or slime), at the water's rest height; a camera
  bobbing at the water line changes medium with it, and the runtime resets its view history then, as at a camera cut.
- Without the native core (Lua meshes, or the map's own faces) nothing changes.

## Draft reply on the issue (not posted; posted only on the user's word)

> Thanks, and good to hear the water itself looks right now. The black sky from under the water was a real bug, and
> today's update of the RTX Remix Workshop item fixes it. The path tracer treated the camera as being in air even when
> you were under water, so it took the water's surface, seen from below, as the way *into* the water: everything above
> the surface was darkened as if it were deep under water, and the sky, being infinitely far away, came out black. RTX
> Water now tells the path tracer when the camera is in the water. Looking up, you see the sky through a bright circle
> in the surface (Snell's window), past it the surface mirrors the water like real water does, and the water tints what
> you see with distance (in a lake, far things fade into the water's colour). If you prefer the old underwater view,
> `rtx_water_underwater_camera 0` in the console brings it back.
