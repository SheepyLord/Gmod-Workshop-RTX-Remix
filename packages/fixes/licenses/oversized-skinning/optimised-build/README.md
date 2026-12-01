# The client module is built with optimisation

Since 2026-12-01 `gmcl_RTXFixesBinary_win64.dll` is compiled in garrysmod_common's `Release` configuration with the
property sheet [release-symbols.props](release-symbols.props). F3 uses the pinned base and nineteen patches, through
`hook-entry`, with `source` tree `aacbae120bdb5207050bad7e4214f91b38ae8394`. The licence covers this file and the
property sheet. [CI pins](../../../../../tools/ci/pins.json) · [Licence](../COPYING) ·
[ADR 0291 and its measurements](../../../../../docs/decisions/0291-the-fixes-client-module-is-built-with-optimisation.md)

## What differs

The pinned garrysmod_common generator gives `ReleaseWithSymbols` no optimisation (`optimize("Debug")`), so every hook
of the module ran unoptimised code on Source's render thread. Its `Release` configuration optimises fully but writes
no debugging information; the property sheet adds that.

| | `ReleaseWithSymbols` (until now) | `Release` with the property sheet |
|---|---|---|
| Compiler | `/Od /Ob2 /Oi /ZI` | `/Ox /Ob2 /Oi /GL /Gy /GF /Zi` |
| Linker | incremental, a PDB | `/LTCG /OPT:REF /OPT:ICF /INCREMENTAL:NO /DEBUG:FULL /CGTHREADS:4 /PDBALTPATH:%_PDB%` |
| Both | `/MT /EHsc /fp:precise /std:c++17`, the same preprocessor definitions | |
| The module through patch 18 | 5,865,984 bytes, 4,646,912 of them code | 1,842,688 bytes, 1,405,440 of them code |

The patch 19 build is 1,843,712 bytes, including 1,406,464 bytes of code. Its matching PDB and the
detour's register use are recorded with the patch. [F3 build record](../hook-entry/README.md)

The switches in the right column were read from the build's own compiler and linker command records. `/PDBALTPATH`
makes the module name its PDB by file name only, so no build folder is written into the shipped file.

## Building it

```powershell
tools\ci\build_modules.ps1 -Only fixes
```

The script takes the configuration and the property sheet from `fixes.client_build` in the CI pins. By hand, after
premake has generated the projects:

```text
msbuild gmcl_RTXFixesBinary.vcxproj /p:Configuration=Release /p:Platform=x64 /p:VCToolsVersion=14.44.35207
    /p:WindowsTargetPlatformVersion=10.0.26100.0 /p:ForceImportAfterCppTargets=<this folder>\release-symbols.props
```

The property is a global one, so the static libraries the module links (garrysmod_common's helpers, lua_shared,
detouring, hde, minhook and scanning, and the SDK's common, LZMA, mathlib, tier1 and tier2) are compiled with the same
settings. RTX Water and the debug module are built as before.

## Repeating a build

- Two builds in the same folder give the same file except for the linker's time stamps (three to six bytes of
  `.rdata` and the header's) and the PDB's identity: measured on three pairs of builds.
- Builds in folders with different paths put every function at the same address with the same length and unwind data
  (`.pdata` is identical), but order about a third of the read-only data differently, and with it the offsets in the
  code that point to that data: measured on five builds. The likely cause is that the compiler derives names from the
  full paths of the source files.
- The module in this package was built with `-Work S:\work`, garrysmod_common at `S:\garrysmod_common` and `-Out
  S:\built`, where `S:` is a drive alias (`subst`) of a scratch folder. A build at those paths with MSVC 14.44.35207
  and Windows SDK 10.0.26100.0 reproduces it.

## Symbols

The PDB is not shipped. `build_modules.ps1` copies it to `<Work>\symbols\gmcl_RTXFixesBinary_win64.pdb`. A PDB from
a rebuild at the same paths describes the shipped code; a debugger has to be told to load it without the identity
check, as before. Optimised code inlines: a stack trace names the function a frame is in, and may leave out callers
that were inlined into it.

## What was looked at before it shipped

The F1b review on 2026-11-29 examined the source through patch 18.

- No hook scans this module's own prologues, walks a caller's frame or checks a return address. The thirteen active
  detour and vtable callbacks keep distinct entry points and unwind records, and the three exports their names and
  ordinals.
- The structured exception guards around foreign calls and header reads are kept, with their unwind data.
- The compiler reports no uninitialised local (`C4700`, `C4701`, `C4703`), and its analysis of twelve hook units no
  `C6001`.
- The floating-point model is `/fp:precise` in both builds; bone transforms keep their explicit SSE sequence.
- Three weaknesses the source already had are unchanged by the build: a hardware mesh group borrows a stack array for
  its triangle statistics and gets its own pointer back at each exit after the guarded block that lends it; the
  texture tracker's call counter is a plain `int`; two of its queue probes run without the lock.

The standalone regressions through patch 18 passed both with the plain compiler flags and with
`/Ox /Ob2 /Oi /GL /Gy /GF`. A subsequent PoC profile found that the lighting detour's target omitted the
first instruction of the engine's prologue. Patch 19 corrects that target and adds a regression covering
the unwind check and both signatures. All 67 checks in the thirteen native-patch test files pass under
both compiler settings.
[Hook-entry regression](../../../../../tools/tests/test_hook_entry.py.md) ·
[Build recipe and packaged image test](../../../../../tools/tests/test_fixes_optimised_build.py.md)
