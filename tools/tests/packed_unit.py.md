# packed_unit.py

A helper of [test_runtime_packed_shaders.py](test_runtime_packed_shaders.py.md) and
[test_runtime_packed_textures.py](test_runtime_packed_textures.py.md); it is no test by itself.

`build(case, name, *files)` takes the named files from the runtime's patches ([`runtime_patch_text.py`](runtime_patch_text.py.md)), writes
them into a folder under `out\tmp`, compiles the C++ sources among them with MSVC (C++17, `/W4 /WX`) together with `third_party/zstd/lib`,
and returns the program's path. The folder goes when the test ends. It raises `SkipTest` where MSVC is missing and `AssertionError` with the
compiler's output when the program does not compile.
