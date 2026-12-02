# test_runtime_ground_colour.py

Checks runtime patch 0136 ([ADR 0302](../../docs/decisions/0302-the-enhanced-ground-has-its-own-colour.md)): the
plain the Enhanced sky draws below the horizon takes its colour from `rtx.atmosphere.numos.groundColor` instead of the
library's grey `groundAlbedo`.

- `test_option_and_default`: the option is declared as a `Vector3` with the near-sky default (0.16, 0.21, 0.28),
  listed in the generated `RtxOptions.md` (which the fork's `test_documentation` compares with the runtime's own) and
  in `docs/RemixNumosAPI.md`.
- `test_the_block_carries_it`: `NumosNightArgs` gains `groundAlbedo` (112 bytes, the colour at byte 96), the host fills
  it from the option through `numosGroundAlbedo` (each channel held to 0 to 1), and the fork's unit test checks the
  layout.
- `test_ground_takes_the_colour`: rebuilt from the patch series, `numosBareGround` takes the albedo as a parameter and
  multiplies by it, and both callers (the composite and the PSR sky) pass `numosNight.groundAlbedo`.

From `tools`, run `python -m unittest tests.test_runtime_ground_colour`. It reads the patch files only (no compiler) and
runs on every platform. Exit 0 means all checks passed.
