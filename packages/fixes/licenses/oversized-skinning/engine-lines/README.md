# RTX fixes for the two Windows x64 engine lines

[engine-lines.patch](engine-lines.patch) is the twenty-first patch to the GPL-2.0 fixes. It follows [bind-pins](../bind-pins/README.md), whose source tree is `69a0c30e59c7a63c74e427d931b6d8ccff17e6bc`. The same source and project generate both clients. The classic Premake option changes the workspace and Lua module name to RTXFixesBinaryMain. The X name stays RTXFixesBinary. Both targets link the source-built tier2 and use local studio-render pointer storage. Shared sources use the public cvar header, standard swaps, macro-safe numeric limits and the Windows compiler's x64 architecture macro. [Licence](../COPYING) · [CI pins](../../../../../tools/ci/pins.json)

The engine-line header selects the native layout from the SDK cvar interface. Before installing hooks the module checks the running engine’s cvar registration and the material-system table length, 151 entries on X and 147 on classic. The table and its following word must lie in materialsystem.dll’s image. Each entry may point to committed executable memory anywhere in the process. The menu-realm engine guard already replaces AllowThreading in place. The next table’s RTTI pointer still points to non-executable data. A short table or an executable continuation past the expected length fails the check. The module derives the game root from its own DLL in `garrysmod/lua/bin`. [Native module decision](../../../../../docs/decisions/0309-the-packages-native-modules-on-both-engine-lines.md)

The public game reported the same Lua branch string as X. The add-on therefore tries the classic DLL first when `garrysmod/bin/win64/lua_shared.dll` exists under `BASE_PATH`, and X first otherwise. A native mismatch permits one retry. If both opens report a mismatch the console names the two attempts and Lua raises the second error.

Each line supplies its own culling sites, studio-render member offsets, model-cache flush check and filesystem call sites. All parts of one culling switch must resolve together. The classic engine has two box tests and five brush branches behind existing switches. The fixes resolve the native Flush(all) signature independently. On each manual reload they compare its live slot with that verified entry. A foreign executable hook defers that flush until the original slot is restored. A different native method or an unreadable or non-executable slot also skips the operation. OpenEx and the other filesystem hook targets still require their measured native prologues and function entries.

## Checked native inputs

| Path | Git object |
|---|---|
| `source` | `6a473f8dd6d6ee760e008eb390b41dacb3be5656` |
| `public` | `7165af4dc4ab4d841a19b7405211b27190bddea6` |
| `premake5.lua` | `6c437fb0defbfa28a0c5259f32b8d287c23aaa83` |

## Build verification

The clean Release x64 follow-up build produced these images. Each imports four tier0 symbols, all present on X, public and dev. The SDK-free tests exercise image ownership, private and foreign-image code, guarded and non-executable pages, and restored model-cache slots. An isolated host calls each built DLL’s actual open export with fixture providers and stops at acceptance or the Lua mismatch. The original DLLs reproduce the rejection of a hooked table in this host. The file audit found 23 live sites on X and 28 on each classic branch, with ten detour entries and eight complete patch groups on each. Rendering, model loading and shutdown still require game-session verification.

| Module | Bytes | Review SHA-256 |
|---|---:|---|
| gmcl_RTXFixesBinary_win64.dll | 1,845,248 | `ab88b7710300be57e660637152b4c1ec29c35fbd349190a0ca5edc70c701d0ff` |
| gmcl_RTXFixesBinaryMain_win64.dll | 1,828,864 | `8d34b3b08c135bf8b9b62c666c246b1f5d8665092ce853e8f2413a319aa69132` |

## Complete files

- [premake5.lua](premake5.lua)
- [source/HardwareSkinningHooks.cpp](source/HardwareSkinningHooks.cpp)
- [source/TinyMathLib.cpp](source/TinyMathLib.cpp)
- [source/advmat_rtx_bridge/src/lua_bindings.cpp](source/advmat_rtx_bridge/src/lua_bindings.cpp)
- [source/culling_fixes.cpp](source/culling_fixes.cpp)
- [source/culling_patches.cpp](source/culling_patches.cpp)
- [source/culling_sites.h](source/culling_sites.h)
- [source/e_utils.cpp](source/e_utils.cpp)
- [source/e_utils.h](source/e_utils.h)
- [source/engine_line.h](source/engine_line.h)
- [source/engine_line_policy.h](source/engine_line_policy.h)
- [source/game_root.h](source/game_root.h)
- [source/game_root_policy.h](source/game_root_policy.h)
- [source/globalconvars.cpp](source/globalconvars.cpp)
- [source/globalconvars.h](source/globalconvars.h)
- [source/hook_entry.h](source/hook_entry.h)
- [source/live_vtable.h](source/live_vtable.h)
- [source/material_pipeline/auto_categorisation/auto_categorisation.cpp](source/material_pipeline/auto_categorisation/auto_categorisation.cpp)
- [source/material_pipeline/material_pipeline.cpp](source/material_pipeline/material_pipeline.cpp)
- [source/material_pipeline/to_pbr/to_pbr.cpp](source/material_pipeline/to_pbr/to_pbr.cpp)
- [source/material_pipeline/to_pbr/usda.cpp](source/material_pipeline/to_pbr/usda.cpp)
- [source/modelload_fixes.cpp](source/modelload_fixes.cpp)
- [source/module.cpp](source/module.cpp)
- [source/patch_group.h](source/patch_group.h)
- [source/patch_manager.cpp](source/patch_manager.cpp)
- [source/patch_manager.h](source/patch_manager.h)
- [source/prop_fixes.cpp](source/prop_fixes.cpp)
- [source/remixapi/remixapi.cpp](source/remixapi/remixapi.cpp)
- [source/remixapi/remixapi.h](source/remixapi/remixapi.h)
- [source/studio_draw_policy.h](source/studio_draw_policy.h)
- [tests/engine_lines_test.cpp](tests/engine_lines_test.cpp)
- [tests/live_vtable_test.cpp](tests/live_vtable_test.cpp)
- [tests/open_fixture/host.cpp](tests/open_fixture/host.cpp)
- [tests/open_fixture/provider.cpp](tests/open_fixture/provider.cpp)
- [tests/test_culling.h](tests/test_culling.h)
- [tests/test_studio_model.h](tests/test_studio_model.h)

[Patch, source and native regression tests](../../../../../tools/tests/test_engine_lines.py.md) · [Lua selection tests](../../../../../tools/tests/test_fixes_selection.py.md) · [Build and corresponding SDK patches](../../../../../tools/ci/build_modules.ps1.md)

The optional-module review extends GPL tests/open_fixture/host.cpp and provider.cpp. optional_behavior.h supplies the registered callback cases, optional_provider.cpp the synthetic services and fixture_context.asm the context getters. The optional host uses NL_TEST_HOOKS. The compiled fixes source and public tree pins are unaffected by these test-only patch blocks.
