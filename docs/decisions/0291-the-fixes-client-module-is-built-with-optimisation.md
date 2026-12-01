# 0291. The fixes' client module is built with optimisation, and its detours start at function entries

Accepted 2026-12-01, the user's "Merge and publish" (their "Yes, build it" of 2026-11-30, to "Build the RTX fixes'
module with optimisation as the next step?", was for building it). Found in performance round 1 and first measured in
[round 2](../handover/perf-round-2-report.md). Codex made the first optimised build (round 1, task F1b) and the patch
that moves the detour (task F3); Claude changed the package's build, found the defect in the game, reviewed, tested and
measured. [Report](../handover/perf-fixes-optimised-report.md).

## Context

- The RTX fixes' client module, `gmcl_RTXFixesBinary_win64.dll`, hooks Source's material binds, texture sets, studio
  draws and model loads. Its hooks run on Source's render thread for every draw of a frame.
- The fixes fork builds it in garrysmod_common's `ReleaseWithSymbols` configuration. The pinned generator gives that
  configuration `optimize("Debug")`: MSVC compiles it with `/Od`, without optimisation. The package's build
  (`tools/ci/build_modules.ps1`) used the same configuration.
- Built optimised from the same source, the module made gm_csgoagency 3 ms a frame slower in the PoC. One of its
  detours, `R_StudioSetupSkinAndLighting`'s, sat five bytes inside the engine function: its signature
  (2025-03-27) matches the function's second instruction in the current game build. The original, called through
  the trampoline, restores RBX from a slot that its skipped first instruction would have written. Unoptimised code
  keeps nothing in RBX and passed the wrong value back to the engine unnoticed; the optimised detour keeps its `this`
  pointer there and then misread the model being drawn.
- The user's rules for these rounds: the same picture, every gain measured, no loader change.

## Decision

- `build_modules.ps1` builds the client module in the generator's `Release` configuration with a property sheet that
  adds a full PDB:
  [release-symbols.props](../../packages/fixes/licenses/oversized-skinning/optimised-build/release-symbols.props).
  The compiler gets `/Ox /Ob2 /Oi /GL /Gy /GF /Zi`, the linker `/LTCG /OPT:REF /OPT:ICF /DEBUG:FULL`, and
  `/PDBALTPATH:%_PDB%` keeps the build folder's path out of the module. The run-time library, the exception model and
  the floating-point model are as before (`/MT /EHsc /fp:precise`).
- `tools/ci/pins.json` names the configuration and the sheet (`fixes.client_build`); the sheet is part of the
  modules' cache key. RTX Water, the debug module and the Advanced Material Editor's bridge are built as before.
- The fixes get a nineteenth native patch,
  [hook-entry](../../packages/fixes/licenses/oversized-skinning/hook-entry/README.md):
  `R_StudioSetupSkinAndLighting` is found by a signature that starts at its first instruction, with the earlier
  signature kept for a game build whose function starts there; and every detour whose target comes from a signature
  scan is installed only where the game's function table (`RtlLookupFunctionEntry`) says a function begins, or has no
  record (a leaf). A target inside a function is refused with one console line and treated as a signature that was
  not found.
- [`tools/qa/hook_signature_audit.py`](../../tools/qa/hook_signature_audit.py.md) makes the same check from the
  sources against any game build, for use after a game update.
- The sheet and a [build record](../../packages/fixes/licenses/oversized-skinning/optimised-build/README.md) ship
  with the module's GPL source in the remixbinary add-on.
- There is no switch in the game: this is how the file is compiled and where its hooks sit. Going back is a revert
  of this change and of the imported module.
- The PDB is not shipped. The build keeps it beside its work folder, and a rebuild at the same paths gives one that
  describes the shipped code.

## Consequences

- Measured in the PoC at 1920x1080 on the low tier, gm_csgoagency: 14.7 to 13.5 ms a frame (68 to 74 FPS); the
  module's own code on the render thread 1.9 to 0.8 ms a frame; the same picture within the noise between launches.
  Where the graphics card sets the frame, the frame stays as it is.
- The fixes no longer hand the engine a wrong RBX from that hook. Two of the engine's three callers read RBX after the
  call; whether they ran in games is not known, and no crash is attributed to it.
- A game update that moves a hooked function's start now costs that hook, with a console line, instead of installing
  it in the wrong place.
- The module is 1,843,712 bytes instead of 5,865,984 (the package is 0.5 MB smaller).
- A build's read-only data order depends on the build folder's path (measured: every function keeps its address and
  length, about a third of `.rdata` is ordered differently); in one folder the build repeats exactly but for time
  stamps and the PDB's identity. A release built on GitHub therefore has the same code as the development build
  tested here without being the same file, as RTX Water's module already was.
- A crash dump's stack names the function a frame is in; callers inlined into it are not listed.
- Optimisation exposed one defect that a code review had not found, and may expose others where no test session
  went. Against that: every standalone regression of the nineteen patches passes with the module's switches, a test
  of the recipe and of the packaged file ([test](../../tools/tests/test_fixes_optimised_build.py.md)), the bind
  cache's self-check (8.1 million binds, no mismatch) and the game sessions in the report.
