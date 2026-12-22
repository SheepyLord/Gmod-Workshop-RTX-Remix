# test_runtime_ice_halos.py

Checks runtime patch 0148 ([ADR 0446](../../docs/decisions/0446-ice-halos-in-the-enhanced-sky.md)): the Enhanced
sky's ice halos where its cirrus is, NUMOS's own 22 degree halo turned off.

- `test_halo_physics` builds and runs the fork's `tests/rtx/unit/test_numos_ice_halos.cpp` with
  `numos_ice_halos.h`, both rebuilt from the runtime patches: the 22 and 46 degree halos at the minimum deviations
  of ice's index (Warren and Brandt 2008), red inside; the sun dogs at Bravais' minimum deviation and none above 61
  degrees; the circumzenithal and circumhorizontal arcs at their elevations, only below 32 and above 58 degrees and
  never on the far side; the parhelic circle; the upper tangent arc touching the 22 degree halo; the darkening inside
  the ring; the prism's inversion. [Compiler and patch inputs](runtime_patch_unit.py.md)
- `test_numos_ring_off_and_the_halo_block` reads patch 0148 and the rebuilt `rtx_numos.cpp` and `rtx_numos_gpu.cpp`:
  the look's halo strength goes to the halo block and NUMOS gets 0, the cirrus map is tracked around the main
  renderer's `beginFrame` only and bound for the G-buffer and the composite, a destroyed map is forgotten.
- `test_halos_only_where_the_cirrus_is_drawn` rebuilds `numos_visible_discs.slangh`, `numos_ice_halos.slangh` and
  the host header generator, and reads the lines the patch adds to both binding files and to the G-buffer pass's
  binding list: the halos are added behind the clouds, only where the screen clouds (camera) or the dome (reflections)
  draw the cirrus, with the library's own cirrus functions and the clouds' key light.
- `test_reflected_halos_take_the_domes_sheet`: a reflected ray's halos sample the cirrus with the reflection dome's
  footprint, not a screen pixel's, so they lie on the dome's soft streaks.
- `test_the_dark_ring_darkens_the_clouds_not_the_sky`: the camera's halos join the clouds' colour before the haze,
  which keeps the sky's share of a pixel above zero, and they never take more than the cirrus' own light. The pictures
  found this, not a test: see [TESTING.md](../../docs/TESTING.md), "The Enhanced sky's ice halos".
- `test_one_halo_copy_per_shader`: Slang inlines the halos at every call, and keeps code behind a constant false, so
  each call is a copy in the shader. The composite and the reflected sky call them once each, `numosVisibleSky` has
  none, and the header keeps each copy small: `min`, `max`, `clamp` and `select` as Slang's
  intrinsics (no `?:` outside the C++ section), one prism evaluation for the sun dogs and the tangent arcs, one
  inversion and one weight in the prism's density.
- `test_options_documented` finds the five `rtx.atmosphere.numos.iceHalos.*` rows with their defaults and limits in
  the rebuilt `RtxOptions.md`.

From `tools`, run `python -m unittest tests.test_runtime_ice_halos`. The compile test uses a temporary directory
under `out/tmp` and skips without MSVC; the patch checks run on every platform. Exit 0 means all applicable checks
passed.
