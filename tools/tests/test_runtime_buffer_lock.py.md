# test_runtime_buffer_lock.py

Builds and runs the fork's `test_buffer_lock.cpp` against `rtx_fork_buffer_lock.h` from patch 0127.
It exercises lock flags, command-stream and GPU hazards, frame boundaries, retained mappings,
live option changes and the diagnostic counters. A second test checks that per-buffer waits default
to on and logging defaults to off. [Compiler and patch inputs](runtime_patch_unit.py.md)

From `tools`, run `python -m unittest tests.test_runtime_buffer_lock`. The compile test uses
`out/tmp` and skips without MSVC. The default check runs on every platform. Exit 0 means all
applicable checks passed.
