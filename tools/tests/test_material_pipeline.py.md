# test_material_pipeline.py

Checks what the RTX fixes do for entities that appear while a map runs. The material pipeline: a prop's few materials in
one frame, a character's hundred a millisecond a frame, each once, none for an entity that is gone, all anew after a map's
clean-up, and only at the end of a frame: in the middle of one a question for a material waits for the game's render
thread. The BlueFlyTrap fix: before an entity's first frame, from the names in its model's file. The Advanced
Material Editor: an entity that no rule can concern is not asked at all. It runs
[`advmat_refresh_harness.lua`](advmat_refresh_harness.lua.md),
[`material_pipeline_harness.lua`](material_pipeline_harness.lua.md) and
[`bft_materials_harness.lua`](bft_materials_harness.lua.md) with LuaJIT and is skipped without it.

Usage: `python -m unittest tools.tests.test_material_pipeline` from the repository. No side effects.
