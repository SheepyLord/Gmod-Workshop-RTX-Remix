# test_runtime_ground_clouds.py

Checks runtime patch 0135 ([ADR 0300](../../docs/decisions/0300-the-enhanced-ground-seen-through-glass.md)): a
reflected or transmitted ray that leaves below the horizon lays the reflection cloud dome over the Enhanced ground
only where a cloud layer lies between its origin and the ground.

- `test_share` builds and runs the fork's `tests/rtx/unit/test_numos_ground_clouds.cpp` with
  `numos_ground_clouds.h`, both rebuilt from the runtime patches: an eye under the deck, under a ground level measured
  on a roof (with and without a sheet round it), above the deck and at its base, in a ground fog sheet, over a sheet
  below the ground. [Compiler and patch inputs](runtime_patch_unit.py.md)
- `test_patch_replaces_the_whole_dome` reads patch 0135: it removes the line that laid the dome over the ground whole
  and adds the share.
- `test_psr_ground_takes_the_share` rebuilds `numos_psr_sky.slangh` from the series: the old line is gone, the share
  takes the origin's cloud-frame height, its height above the sky's ground and both layers with their tops, and the
  dome is sampled only when the share is above zero.

From `tools`, run `python -m unittest tests.test_runtime_ground_clouds`. The compile test uses a temporary directory
under `out/tmp` and skips without MSVC; the patch checks run on every platform. Exit 0 means all applicable checks
passed.
