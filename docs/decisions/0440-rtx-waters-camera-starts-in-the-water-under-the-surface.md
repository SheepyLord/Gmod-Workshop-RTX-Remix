# 0440. RTX Water's camera starts in the water under the surface

- **Status** Accepted 2026-12-20 (package only), the user's request "Further investigate and address" the reporter's
  follow-up on GitHub issue 46 and their confirmation that the view up from under the water is wrong, "when looking up
  in water (to mesh or sky)".
- **Scope** RTX Water's native core (a fifth patch, both module builds), its `cl_native.lua`, the build pins and
  records, tests. Supersedes the reason R16 gave in `tools/ci/pins.json` for building native Version 4
  ("a behaviour change"), not R16's decision to build the shipped source.

## Context

After [ADR 0429](0429-rtx-water-keeps-the-maps-water-faces-undrawn.md) the reporter of GitHub issue 46 (an RTX 5070 Ti)
found the water itself right, and the sky black when seen from under it; in their screenshot the city beyond
gm_construct's lake shows through the surface tinted deep blue and the sky over it is black.

The runtime traces every camera ray as starting in air unless the camera is given a medium (the Remix API's
`SetCameraMediumMaterial`, or a fog replacement material). Its translucent model flips a ray's "inside a medium" at
each transmission (`translucentSurfaceMaterialInteractionCalcSpecularTransmissionSample`, `insideMedium =
!insideMedium`) and chooses the refractive indices and the total internal reflection test by that flag. RTX Water's
surface faces up, so seen from below the first crossing was taken for a way *into* the water: the surface bent rays
the wrong way, never mirrored the water past the critical angle and showed no Snell's window, and everything above
it was attenuated as if seen through water, at RTX Water's absorption (Clear spring: 0.62, 0.89, 0.97 over 150
units): far geometry blue, the sky, at infinite distance, black.

The fix existed. The RTX fixes fork's `a7a2de7` (2026-10-26, native Version 5, tested then on gm_poolrooms' canal)
added `SetCameraInWater`, and the packaged Lua has called it since, when the core has it. R16 (2026-11-04) made
GitHub build the package's native binaries and pinned RTX Water's native source to Version 4, the bytes then shipped,
calling Version 5 "a behaviour change"; nothing rejected it, and the four RTX Water patches since were written on
Version 4. So the shipped core never had the function and the Lua's check found nothing.

## Decision

1. **A fifth RTX Water patch, `rtxwater-camera-medium.patch`, carries Version 5's change onto the package's patched
   Version 4**, both module builds (`gmcl_rtxwater_win64.dll`, `gmcl_rtxwaterMain_win64.dll`): `SetCameraInWater(inWater)`
   makes RTX Water's own API material the camera's medium while the view is in the water and clears it when the view
   leaves the water and before the material is destroyed; `Stats().cameraInWater`; `RTXWaterNative.Version` 5. The
   call emits device commands without the device lock, so it goes to the render thread with the material's jobs
   (`destroyAll` drops it with a material that never reached the render thread). It is sent again every frame: the
   runtime forgets the medium when it clears its scene, and a restyled material takes over at once; a medium that does
   not change costs a cache lookup and no history reset.
2. **The pin stays at Version 4** (`fixes.rtxwater_commit`): the four patches apply to its tree, and moving the pin to
   `a7a2de7` would need them rewritten for nothing.
3. **The Lua asks the engine** (`util.PointContents(EyePos())`, water or slime) once per drawn frame from RTX Water's
   draw hook, which leaves out depth and sky passes, as `a7a2de7`'s Lua does. A client setting,
   `rtx_water_underwater_camera` (saved, default 1), leaves the camera in air at 0: the view before, for comparison
   and as a way back.

Not chosen: a fog replacement material (the runtime's other way to start the camera in a medium) needs the hash of each
map's underwater fog state; a runtime change cannot know where a map's water is; a second Remix API client (the engine
guard) would set the process-wide API version again, which the runtime keeps from the latest initialization.

## Consequences

- From under RTX Water the surface shows Snell's window, with the sky and the world above through it, and mirrors the
  water past the critical angle (48.6 degrees at 1.333); the water dims and tints what the camera sees with distance,
  by the water type's colour and clarity (the runtime's media absorb and do not scatter, so deep views go dark rather
  than hazy). Views from above the water do not change.
- The runtime resets its view history when the camera crosses the surface, a frame of noise, as with any camera cut.
  A camera bobbing at the water line changes medium with the engine's answer for its origin, as Source's own
  underwater view does; the waves' displacement is not taken into account.
- The Enhanced sky leaves out its haze and sun rays while the camera is in a medium (the runtime's
  `m_hazeActive`/`airCamera`), as it was written to.
- Without the native core (Lua meshes, or the map's own faces) nothing changes: there is no API material to give.
- Measured in the copy of the public build on gm_construct's lake ([report](../handover/issue46-underwater-report.md)):
  looking up, the sky's mean colour (119, 151, 171) against (2, 3, 4) before; from above the two settings differ by
  noise (1.5, 1.1, 1.0 of 255); a wall 80 units away is crisp, one 300 units away faint in water of clarity 150 and
  clearer at 600, and far views fade into one colour, the runtime's own underwater rendering (the same with its
  volumetrics off).
- Tests: `tools/tests/test_rtx_water_underwater.py` and its LuaJIT harness (the engine's answer, slime, once a frame,
  the setting, an older core, no core) and the build records; `test_rtx_water_large.py` no longer requires its patch
  to be the last.
