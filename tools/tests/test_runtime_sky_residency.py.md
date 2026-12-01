# test_runtime_sky_residency.py

Builds and runs the fork's `test_sky_residency.cpp` with the residency and sky-mode headers
reconstructed from the runtime patches. It checks the ten-second grace period, quick switches,
long gaps between presents, live toggles, the VR mode choice, Standard debug views and the raster
fallback. A second test checks that patch 0130 enables inactive sky release by default.
[Compiler and patch inputs](runtime_patch_unit.py.md)

From `tools`, run `python -m unittest tests.test_runtime_sky_residency`. The compile test uses a
temporary directory under `out/tmp` and skips without MSVC. The option check runs on every
platform. Exit 0 means all applicable checks passed.
