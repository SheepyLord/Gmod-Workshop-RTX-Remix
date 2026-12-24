# advmat_refresh_harness.lua

Runs the Advanced Material Editor's `cl_50_apply.lua` with a small stand-in for the game. Entities appear: one that no rule
can concern is not asked for its materials, one with a rule, a rule of its own, a preview or in the client's own mode is, and
what a rule did to an entity is taken back when the rule goes.

Usage: `luajit advmat_refresh_harness.lua <cl_50_apply.lua>`; [`test_material_pipeline.py`](test_material_pipeline.py.md)
calls it. It prints `PASS`, or fails with the check that did not hold. It writes nothing.
