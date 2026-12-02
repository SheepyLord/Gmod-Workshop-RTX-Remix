# generate_exports.py

Reads the AMD64 PE32+ exports of `winmm.dll` or `wsock32.dll` with Python's standard library and
generates forwarding metadata, a module definition file and MASM leaf thunks. Preserves every nonempty EAT ordinal,
every exported name and ordinal-only entries. Does not copy system DLL bytes into the repository.

```powershell
python loader\proxy\generate_exports.py
python loader\proxy\generate_exports.py --name all --check
python loader\proxy\generate_exports.py --name wsock32 --dll "$env:SystemRoot\System32\wsock32.dll" --output out\exports\wsock32
```

`--name` takes `winmm` (the default), `wsock32` or `all`. For one proxy, `--dll` defaults to
`%SystemRoot%/System32/<name>.dll` and `--output` to `generated/` for winmm or `generated/wsock32/`
for wsock32. `--name all` uses both sets of defaults. Generation writes `exports.json`, `exports.h`
(including the system DLL's name), `<name>.def` and `thunks.asm` for each selected proxy.
`--check` reads the committed JSON, verifies that it covers the system's ordinals and names,
and regenerates the expected text in memory to catch drift between generated files. A committed
superset is accepted for older Windows versions, whose absent slots use the zero-return fallback.
CMake checks both sets before linking, and CTest repeats the check. The C++ export tests compare
each built proxy with its system DLL.

Exit 0 with counts on success, 1 for missing exports, stale files, PE or file errors, and 2 for
invalid arguments, including `--dll` or `--output` with `--name all`. Generation writes only the
four text files per proxy. Check mode is read-only.
