# build_modules.ps1

The package workflow builds seven Windows x64 DLLs with this script. The two fixes clients come from one patched source tree. The X client keeps the RTXFixesBinary Lua name. The classic client uses RTXFixesBinaryMain. Water and debug each have an X and a classic build. The material editor bridge uses the X helper. [CI pins](pins.json)

```powershell
tools\ci\build_modules.ps1
tools\ci\build_modules.ps1 -Only fixes,fixes-classic -Work <work> -Out <built>
tools\ci\build_modules.ps1 -Only fixes-classic -FixesClone <fixes-clone> -GmodCommonClassic <classic-helper> -Premake <premake-exe>
```

| Parameter | Use |
|---|---|
| `-Only` | Select one or more of `fixes`, `fixes-classic`, `rtxwater`, `rtxwater-classic`, `rtxdebug`, `rtxdebug-classic` and `advmat`. The default includes all seven. |
| `-Work`, `-Out` | Build scratch and collected binaries. Defaults are `out/ci/work` and `out/ci/built`. Compiler temporary files use the work directory. |
| `-FixesClone` | Local fixes clone containing the base and, for an optional module build, its pinned revision. |
| `-GmodCommon`, `-GmodCommonClassic` | Local X and classic helper repositories with their submodule checkouts. The script borrows Git objects into private checkouts. It fetches missing pinned revisions from their recorded sources. |
| `-Premake` | Local premake5.exe 5.0.0-beta2. Without it the script verifies the pinned official archive. |
| `-VCToolsVersion`, `-WindowsSdk` | MSVC toolset and Windows SDK. Recorded defaults are 14.44.35207 and 10.0.26100.0. |
| `-RunUrl` | Optional workflow run recorded in provenance. |

## Build inputs and outputs

Each invocation starts a fresh directory under `-Work`. The selected engine lines get independent helper, SDK, fixes, generated project, object and static library trees. This matters when SDK headers change. An incremental MSBuild can retain an object compiled against an earlier external header. A short drive alias is supported for local worktrees with long paths.

The builder checks each helper commit and the gitlinks declared by its parent, including nested MinHook. The classic SDK deliberately uses its separately pinned master revision in place of the helper's older gitlink. Patches are applied to the index in the repository that owns each file. Each recorded subtree or blob must match before the builder writes the patched files. The X ModuleLoader patch stays on X. Classic uses the Premake compatibility patch, the SDK patch and the nested MinHook patch.

On classic the builder verifies the SHA-256 of each [export definition](classic-exports/README.md) and invokes the selected toolset's AMD64 Library Manager with `/def /machine:x64 /Brepro`. The import archives are generated under the private classic SDK. Its tier2 library comes from source and supplies the material-system pointer.

Both clients apply the same fixes patches (`fixes.patches`) to the base and check `fixes.patched_tree`. The classic build passes `--classic-fixes` to Premake. This explicitly changes the workspace, client target and Lua module name. Engine-specific C++ code derives its line from the SDK's own cvar interface version. Both builds use Release x64 and the [LTCG/full-PDB property sheet](../../packages/fixes/licenses/oversized-skinning/optimised-build/README.md).

For either optional module the builder restores the Version 4 Water tree, applies its patches (`fixes.rtxwater_patches`, five since GitHub issue 46; the fifth carries Version 5's camera medium) and verifies the result. The optional_module_lines pins bind both output names to the selected SDK record. Both modules compile engine_open.cpp from that tree. The debug module applies its two patches (`rtxdebug.patches`) in a private copy of its [recorded checkout](../../packages/fixes/licenses/rtxdebug/Source.md). The bridge uses its existing CMake build and tests. The script collects DLLs as `<Out>/<part>/<path>`, saves the two client PDBs in `<Work>/symbols` and records each binary by SHA-256 in `<Out>/provenance-modules.json`. Per-line records include the engine line, toolchain, selected dependency pins and patches, checked source identities and the hashes of any generated import libraries and their definitions. A subsequent selective build retains records for existing binaries whose hashes still match.

Requires Git, MSBuild and MSVC x64. The bridge also needs CMake. Local donors and Premake allow an offline build when all selected revisions are available. Exit zero means all selected builds succeeded. A bad pin, patch, library definition or native tool failure stops the build.

## Earlier build measurements

Checked 2026-11-04 on this machine with the local fixes clone, garrysmod_common and premake: all four
built, each the size of the shipped file (5,491,712; 274,944; 428,032; 316,416 bytes); the patched
native tree equals `913bb6b`.

Checked 2026-11-05 (R19, `-Only fixes,rtxwater`, the local fixes clone and garrysmod_common, premake
downloaded and checked): both recorded trees matched; `gmcl_RTXFixesBinary_win64.dll` 5,512,192 bytes,
SHA-256 `ba3fb505...4a0da`; `gmcl_rtxwater_win64.dll` 281,088 bytes, SHA-256 `970f9dbd...fe5a9`.

The F1 audit checked the generated x64 project and the actual compiler command in the P3 build.
The pinned garrysmod_common `premake/generator.lua` selects `optimize("Debug")`, symbols, the release CRT
and `NDEBUG` for `ReleaseWithSymbols`. MSVC receives `/Od /Ob2 /Oi /ZI`. The compiler accepts automatic
inlining but disables general optimization. The generator's separate `Release` configuration uses
`optimize("Full")`, link-time optimization and no symbols. A future optimized profiling configuration can use
the Release optimization settings with program-database debug information (`/Zi` and linker `/DEBUG`).
F1 uses the original code-generation settings. The package's [source and test notes](../../packages/fixes/licenses/oversized-skinning/bind-cache/README.md)
describe its two console switches and counters.

Checked 2026-12-01 (ADR 0291, `-Only fixes` and `-Only fixes,rtxwater`, the local fixes clone, a copy of
garrysmod_common and premake, under a drive alias): the recorded trees matched; `gmcl_RTXFixesBinary_win64.dll`
1,842,688 bytes with 1,405,440 of code, SHA-256 `2adab77f...b207f7`, its compiler and linker command records showing
`/Ox /Ob2 /Oi /GL /Gy /GF /Zi` and `/LTCG /OPT:REF /OPT:ICF /DEBUG:FULL /CGTHREADS:4 /PDBALTPATH:%_PDB%`; 18-24 s a
build. Two builds in one folder differ only in time stamps and the PDB's identity; builds in folders with other
paths keep every function's address and length and order the read-only data differently
([build record](../../packages/fixes/licenses/oversized-skinning/optimised-build/README.md)). RTX Water, built after
the client module in the same run, has the size, the code size and the function table of the packaged one.

F3 built the client module alone with the local inputs and the same drive alias. The source tree
matched `aacbae120bdb5207050bad7e4214f91b38ae8394`. The module is 1,843,712 bytes and the linker
PDB is 24,236,032 bytes. [F3 hashes, symbols and disassembly](../../packages/fixes/licenses/oversized-skinning/hook-entry/README.md)
