# test_runtime_radiance_cache.py

Reads runtime patch 0153 ([ADR 0461](../../docs/decisions/0461-the-radiance-cache-stays-over-a-camera-cut.md)): NVIDIA's
neural radiance cache stays over a camera cut, and its library no longer holds the memory of replaced networks.

- `test_a_jump_of_the_view_alone_keeps_the_cache`: the frame's other reasons to start histories anew are known before
  the view's own, and a cleared scene still starts the cache anew.
- `test_the_box_moves_in_the_shader_constants`: a moved box starts the cache anew without a new network, and the build
  fails if a later library encodes positions in another way.
- `test_the_networks_held_are_bounded`: a start takes a new network only while the library holds fewer than two replaced
  ones.
- `test_a_start_learns_from_whole_paths`: a cache that starts anew learns from whole paths and is not asked at first.
- `test_the_forks_own_test_is_there` and `test_no_later_patch_drops_it` read the whole series.
- `test_the_buffers_live_as_long_as_the_frames_that_use_them` reads runtime patch 0263
  ([ADR 0731](../../docs/decisions/0731-the-radiance-caches-buffers-live-as-long-as-the-frames-that-use-them.md)): each call with which the
  library records commands comes right after the line that has the command list hold its buffers, and no later patch drops one.

It starts no game and needs no graphics card; the fork's `test_nrc_reset` tests the rules themselves. From `tools`, run
`python -m unittest tests.test_runtime_radiance_cache`. Exit 0 means all checks passed.
[Patch reader](runtime_patch_text.py.md)
