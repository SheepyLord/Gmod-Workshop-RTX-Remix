# test_lua_safety.py

The Hotloader source comparison first reverses the expression patch, then
the earlier patches in their documented order.

Checks the security review's fixes of 2026-12-21
([ADR 0454](../../docs/decisions/0454-nothing-of-a-modules-state-held-while-lua-runs.md)) in the RTX fixes' module, the
debug module and the Model Hotloader's natives: no native function holds a pointer into its module's state while Lua may
run, and a Remix option takes text only in the form its reader knows.

```powershell
cd tools; python -m unittest discover -s tests -p test_lua_safety.py -v
```

- **The patches** (`PatchFiles`): the fixes' twenty-sixth patch,
  [lua-safety](../../packages/fixes/licenses/oversized-skinning/lua-safety/README.md), follows `rigid-hardware` in
  `tools/ci/pins.json` and the debug module's [second patch](../../packages/fixes/licenses/rtxdebug/lua-safety/README.md)
  its engine-lines patch; each folder's complete files are the patch's after side by blob id, and the patch taken off them
  its before side; the recorded trees are the last patches'. The Model Hotloader's
  `packages/model-hotloader/source/lua-safety.patch` comes off its source.
- **What the regressions cannot see** (`NothingHeldWhileLuaRuns`): each of `RTXMapReader`'s 29 functions builds its answer
  through `answer`, or is one of the nine that push only numbers or copies; only `Load` and `Unload` let go of the map;
  the four functions of `RemixConfig` that take an option's text ask the policy first; the texture tracker's two requests
  wait for its three walks; the Hotloader reads poses with raw reads, pushes nothing under a lock and opens a draw's scope
  before it finds the character.
- **The regressions** (`Regressions`; Windows with the VS 2022 Build Tools), compiled with `cl /EHsc /std:c++17 /W4 /WX`
  on the sources as the patches leave them: `cache_walks_test`, `map_reader_lua_test` (a stand-in Lua whose finalizer
  unloads the map, loads another or raises an error wherever Lua may collect; and maps with edges that name no vertex,
  [ADR 0512](../../docs/decisions/0512-an-edge-no-face-uses-does-not-cost-the-map.md)), the debug module's `ledger_test` and
  `render_policy_test`. The option policy's own regression runs in [test_lua_guards.py](test_lua_guards.py.md).
- With `NL_FIXES_BUILT` naming `build_modules.ps1`'s output, both built debug modules run on synthetic engines
  ([fixture build](build_fixes_open_fixture.ps1.md)): `restore`, `owner` and `reenter`, where `RemixConfig`'s Lua sets,
  restores and asks for all restores from inside a set, a restore and the close.

The Model Hotloader's C++ test, `draw_scope`, is in its own source and runs with that build's CTest.

Reads only this repository; the C++ checks write and remove scratch folders under `out\tmp`. Exit codes: unittest's.

The native source check removes the Alive 6 patch, the two earlier Alive patches and their predecessors in reverse order before verifying the Lua binding patch.

The source replay removes the live shader changes, then the recovery changes and the earlier patches to reconstruct the original tree.

The reverse application check removes the change of renderer (`renderer-change-20261228`), then the Source impact index
and mask patches, before the Source shader change.
