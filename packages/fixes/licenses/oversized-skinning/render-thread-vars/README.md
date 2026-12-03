# Material variables found off the main thread without the symbol search

[render-thread-vars.patch](render-thread-vars.patch) is the twenty-second native patch to the GPL-2.0 RTX fixes.
It follows [engine-lines](../engine-lines/README.md), whose `source` tree is
`6a473f8dd6d6ee760e008eb390b41dacb3be5656`. The twenty-two patches produce
`36a904743cf8db2cce1a886c0a9a4c1060afdf2d`. [CI pins](../../../../../tools/ci/pins.json) · [Licence](../COPYING) ·
[ADR 0331](../../../../../docs/decisions/0331-the-rtx-fixes-find-material-variables-off-the-main-thread-without-the-symbol-search.md)

`IMaterial::FindVar` finds a variable by its name's symbol, which the material system looks up in a shared symbol
table. The Source SDK's `CUtlSymbolTable::Find` keeps the string it searches for in a member of the table while it
walks its tree, under a read lock only, so two threads searching at once can each miss. The texture tracker searched
from the render thread for binds (`$basetexture`, `$basetexture2`, `$envmap`, `$detail`, `$bumpmap`, and the bind
cache's checks), and the material pipeline's categorisation did for its own names when the tracker's hooks ran it.
Under queued rendering the game's own lookups on the main thread then missed now and then: Lua's
`IMaterial:GetTexture` returned nil for a frame, on any material, and GMod's Derma skin raised
`lua/derma/derma_gwen.lua:14: attempt to index local 'tex' (a nil value)` when it painted in such a frame
([branch-gates-report.md](../../../../../docs/handover/branch-gates-report.md)).

`render_thread_vars.h` records the thread that opens the module, the game's main thread. There
`RenderThreadVars::FindVar` is the engine's `FindVar(name, &found, false)`, unchanged. On any other thread it walks the
material's own parameters (`ShaderParamCount`, `GetShaderParams`): a name is compared as text with each parameter's
`GetName()` until one matches, then by the `GetNameAsSymbol()` that thread learned. An absent variable is null there,
and a material that is not precached yet has none: reading its texture would precache it, and the engine's precache
searches; the engine precaches it in its own `Bind`. Every material variable lookup of the module goes through it;
the bind cache's `SamplerLookup` (`FindVarFast`, checked with `FindVar`) is used on the main thread only.

`RenderThreadVars::FindMaterial` does the same for materials by name. The pipeline's and categorisation's retries ask
for materials by name from the render thread, and `FindMaterial` loads a material it does not have, which parses
and names its variables on the calling thread. Off the main thread the helper asks only for a material
`IsMaterialLoaded` says the system has (the slot after `FindMaterial` on both engine lines) and answers null
otherwise, where `FindMaterial` gave the error material.

## Complete files

| File | Change |
|---|---|
| [render_thread_vars.h](source/render_thread_vars.h) | New: `RecordMainThread`, `OnMainThread`, `Walk` (the parameter walk with a thread's learned symbols, 64 names; nothing for a material not precached), `FindVar`, `FindMaterial` |
| [module.cpp](source/module.cpp) | `GMOD_MODULE_OPEN` records the main thread first |
| [d3d9_texture_tracker.cpp](source/d3d9_texture_tracker.cpp) | `GetMaterialTexture`, the `$detail` and `$bumpmap` checks and `RescanAllMaterials`' material through the helpers; `SamplerVar`: `SamplerLookup` on the main thread, the walk elsewhere, for `LiveSampler` and `HasLiveTexture` |
| [material_pipeline.cpp](source/material_pipeline/material_pipeline.cpp) | Two `$basetexture` lookups; the three materials by name (the blocking path, the pending retry, the quick stages) |
| [auto_categorisation.cpp](source/material_pipeline/auto_categorisation/auto_categorisation.cpp) | `$decal`, `$vertexcolor`, `$selfillum`, `$emissive`; the emissive check's materials by name |
| [to_pbr.cpp](source/material_pipeline/to_pbr/to_pbr.cpp) | The 22 lookups of ToPBR's material reading; its two materials by name |
| [material_lua_bindings.cpp](source/remixapi/material_lua_bindings.cpp) | `$basetexture` |
| [render_thread_vars_test.cpp](tests/render_thread_vars_test.cpp) | The main thread keeps `FindVar` (dummy included); other threads find by name, then symbol, with no table call; absent and not precached are null; a learned symbol decides; per-thread symbols under two threads; a full cache falls back to text; a material by name off the main thread only when loaded, never loaded there |

## Built modules

Built with `tools/ci/build_modules.ps1 -Only fixes,fixes-classic` at the recorded settings of the
[optimised build](../optimised-build/README.md) (`Release` with the full-PDB property sheet), the twenty-two patches
checked against `fixes.patched_tree`:

| Module | Bytes | SHA-256 |
|---|---:|---|
| gmcl_RTXFixesBinary_win64.dll | 1,850,368 | `4139f9565b1ac4850f9c77f9dec743475fdb224571bdb65e095efb5e96b118cf` |
| gmcl_RTXFixesBinaryMain_win64.dll | 1,834,496 | `14835eb3fdb14e7bf3d5034dc72426d957799af06d3617d66c6e1857fcc10e98` |

The [offline test](../../../../../tools/tests/test_render_thread_vars.py.md) checks the complete files against both
sides of the patch, that no patched source calls a material's `FindVar` or `FindVarFast` directly, and compiles the
regression with MSVC.
