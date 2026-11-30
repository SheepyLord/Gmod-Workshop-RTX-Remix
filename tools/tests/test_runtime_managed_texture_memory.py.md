# test_runtime_managed_texture_memory.py

Builds and runs the fork's `test_managed_texture_memory.cpp` with `d3d9_managed_memory.h` as
patches 0024, 0028 and 0125 leave them. The test covers the 300-second GMod default, locked and
unrestorable images, selection above and below budget, readback and release limits, and disabling
long-idle release. The Python gate also checks how the device selects the launch default for GMod
and other games. [Compiler and patch inputs](runtime_patch_unit.py.md)

From `tools`, run `python -m unittest tests.test_runtime_managed_texture_memory`. The compile test
uses `out/tmp` and skips without MSVC. The launch-option check runs on every platform. Exit 0 means
all applicable checks passed.
