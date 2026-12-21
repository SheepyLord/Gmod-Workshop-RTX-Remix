# test_runtime_dome_zenith.py

Checks runtime patch 0144 ([ADR 0441](../../docs/decisions/0441-no-starburst-at-the-zenith-in-reflections.md)): the
reflection cloud dome that reflected, refracted and other secondary rays read is a copy whose rows within 45 degrees
of the zenith and the nadir are blurred along the azimuth, so the clouds overhead in water, glass and mirrors are no
starburst of streaks.

- `test_rows_and_rings` builds and runs the fork's `tests/rtx/unit/test_numos_dome_zenith.cpp` with
  `numos_dome_zenith.h`, both rebuilt from the runtime patches: no row within 45 degrees of the horizon is filtered and
  every row past it is, the nadir's rows as the zenith's, the reader's footprint as wide across the meridian as along
  it, narrow features removed and wide ones kept, and a dome of one jittered value per texel read as
  `sampleCloudDomeLutSmooth` reads it on rings around the zenith; each ring's roughness must fall below 0.35 of the
  unfiltered dome's, and rings below 43 degrees must read the same values to the bit.
  [Compiler and patch inputs](runtime_patch_unit.py.md)
- `test_patch_moves_the_readers_to_the_copy` reads patch 0144: it removes the two bindings of NUMOS's own dome and
  creates the header, the bindings, the shader and the unit test.
- `test_host_binds_the_copy_after_the_bake` rebuilds `rtx_numos.cpp` from the series: the common and composite
  bindings take `cloudDome(out)`, the pass runs after NUMOS's `beginFrame` (which bakes the dome) and before the No
  horizon renderer, it follows `rtx.atmosphere.numos.cloudDomeZenithFilter` and Fast Cloud Reflections, rebuilds the
  copy's mips, falls back to the dome when it did not run, and is released with the sky's resources.
- `test_shader_filters_only_tall_rows` rebuilds the pass: rows below the copy threshold are copied, a row wraps without
  taking its first column twice, and the weights are normalised.
- `test_option_is_on_by_default` checks the option's declaration and its row in the fork's `RtxOptions.md`.

From `tools`, run `python -m unittest tests.test_runtime_dome_zenith`. The compile test uses a temporary directory
under `out/tmp` and skips without MSVC; the patch checks run on every platform. Exit 0 means all applicable checks
passed.
