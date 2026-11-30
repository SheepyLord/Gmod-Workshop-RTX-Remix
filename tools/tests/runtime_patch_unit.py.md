# runtime_patch_unit.py

The runtime gates call `run_unit(source, *headers)` with paths relative to the fork root. It takes
the unit test and its dependencies as the complete patch series leaves them and builds them with
MSVC x64, C++17, warnings as errors and assertions enabled. [Patch reader](runtime_patch_text.py.md)

The helper runs inside unittest. It returns the compiler and program output, fails the test on a
compile or run error, and skips it when the Windows toolchain is unavailable. The temporary sources
and executable live under `out/tmp` and are removed after the test.
