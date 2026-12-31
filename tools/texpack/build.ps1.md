# build.ps1

Builds [`texpack.exe`](README.md) with MSVC x64, CMake and Ninja into `out\build\texpack`.

```powershell
tools\texpack\build.ps1 [-Jobs 6]
```

[`tools\build.ps1`](../build.ps1.md) `-Config Release` runs it, and [`pack_textures.py`](../pack_textures.py.md) when the program is missing
or older than its source. It enters the compiler's environment by itself ([`VsDevEnv.psm1`](../lib/VsDevEnv.psm1.md)), keeps scratch files in
`out\tmp` and puts `TEMP` back. **Exit:** 0 built; otherwise the exit code of CMake or the compiler.
