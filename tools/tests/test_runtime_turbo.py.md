# test_runtime_turbo.py

Reads runtime patches 0154-0162, the renderer's part of the performance round of 2026-12-23, and holds what a later merge
must not lose:

- `test_the_options_and_their_defaults`: every new option with its default, as `RtxOptions.md` lists them.
- `test_a_shared_summary_is_ready_only_when_it_is_written`: a geometry worker publishes its result last.
- `test_copies_ahead_of_the_frame_need_a_queue_of_their_own`: mesh copies go ahead of the frame only on a transfer queue, and
  never for a buffer the GPU is about to write.
- `test_large_cards_keep_idle_copies_packed`: the size of the card decides whether idle textures' CPU copies stay packed.
- `test_moving_objects_take_no_micromap`: a character's acceleration structure is not built anew each frame.
- `test_a_merged_structure_is_restored_only_for_its_own_instances`: no instance is drawn twice.
- `test_shaders_with_options_built_in_are_for_nvidia_and_have_a_way_back`: other cards and `rtx.bakeShaderOptions = False`
  run the general shaders.
- `test_what_changed_the_picture_stays_out`: three ideas that lost pixels are in none of the patches.
- `test_the_forks_own_tests_are_there`: the fork builds its unit tests of this round.

It starts no game and needs no graphics card. From `tools`, run `python -m unittest tests.test_runtime_turbo`. Exit 0 means
all checks passed. [Patch reader](runtime_patch_text.py.md)
