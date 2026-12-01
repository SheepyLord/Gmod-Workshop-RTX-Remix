# test_runtime_game_render_target.py

Builds and runs the fork's `test_game_render_target.cpp` with the headers reconstructed from the
runtime patch series. It checks first and last use across threads, report order and timing, released
targets with queued reads, logical and allocated sizes, and which D3D9 resources can defer their
image allocation. The option check reads the render-target option header as 0131 leaves it.

The gate also compiles 0131's `test_recorded_clear.cpp` and `d3d9_recorded_clear.h`. It tests
depth and stencil overwrites, separate subresources and overlapping rectangles, then compares
replay against eager pixel writes after each of 1,000 seeded clears. The fixture supplies the
Vulkan value types and aspect bits used by this CPU test. The fork suite also runs the eager
and deferred D3D9 pixel tests on an offscreen device.
[Vulkan declarations](recorded_clear_include/vulkan/vulkan_core.h) · [Compiler and patch inputs](runtime_patch_unit.py.md)

From `tools`, run `python -m unittest tests.test_runtime_game_render_target`. The compile tests use
temporary directories under `out/tmp` and skip without MSVC. The option check runs on every
platform. Exit 0 means all applicable checks passed.
