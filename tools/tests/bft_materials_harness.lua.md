# bft_materials_harness.lua

Runs the RTX fixes' `cl_fix_bft_materials.lua` with a small stand-in for the game. Entities appear: their materials are fixed
before the frame is drawn, an ordinary one is not asked for them (its model's file names them), one with a glow overlay has
it hidden at once, and what is no model file is asked as before.

Usage: `luajit bft_materials_harness.lua <cl_fix_bft_materials.lua>`; [`test_material_pipeline.py`](test_material_pipeline.py.md)
calls it. It prints `PASS`, or fails with the check that did not hold. It writes nothing.
