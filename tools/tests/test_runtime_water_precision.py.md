# test_runtime_water_precision.py

Checks the scope of the water correction in runtime patch 0269. Only the primary G-buffer path can
move a hit. The tests check the exclusions for glass, protected pools, roofs, sprites and the wrong
geometry. They verify that the texture and the horizontal hit move together before shading and that
the patch leaves height and shared hit packing alone.

Run `tools/check.ps1 --only test_runtime_water_precision`. It reads the patch using
[runtime_patch_text.py](runtime_patch_text.py.md). It writes no fixtures and exits with the unittest
result. The runtime's `test_water_optics` exercises the arithmetic on both sides of the plane,
including invalid rays and oblique views. The source checks here require no graphics card or compiler.
