# material_pipeline_harness.lua

Runs the RTX fixes' `cl_material_pipeline.lua` with a small stand-in for the game: entities appear, and each
material's fixer takes a fifth of a millisecond on a clock of the harness.

Usage: `luajit material_pipeline_harness.lua <cl_material_pipeline.lua>`; [`test_material_pipeline.py`](test_material_pipeline.py.md)
calls it. It prints `PASS`, or fails with the check that did not hold. It writes nothing.
