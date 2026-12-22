# RTXDebug: copies of its lists, and option values on one line

[rtxdebug-lua-safety.patch](rtxdebug-lua-safety.patch) is the debug module's second patch here. It follows
[engine-lines](../engine-lines/README.md), whose `source` tree is `46144d532c0f10ad29721d76fc5c4b817c7e3920`, and gives
`a4b80166b077f158f30e3002d47a27479e98b9ae`, version 0.2.3. [CI pins](../../../../../tools/ci/pins.json) ·
[Source and provenance](../Source.md) ·
[ADR 0454](../../../../../docs/decisions/0454-nothing-of-a-modules-state-held-while-lua-runs.md)

Pushing a string or a table onto Lua's stack can run Lua (the garbage collector's finalizers), and that Lua may call
the module again. Its lists of overrides, saved settings, watches and patches were gone over in place while their
entries were pushed. Now:

- [ledger.h](source/ledger.h): the lists the module keeps, by name. They hand out copies only, and an entry
  is taken out before it is worked on. [remix_debug.cpp](source/remix/remix_debug.cpp) and
  [engine.cpp](source/engine/engine.cpp) use it; [memory_debug.cpp](source/memory/memory_debug.cpp) copies its lists
  before it pushes them.
- [lua_util.h](source/lua_util.h): `SetString` copies its text before the first push.
- [render_policy.h](source/render_policy.h): `IsPlainValue`. An option's value is one line of plain text on both
  of the module's routes, the Remix API's included, which the fixes' policy does not see.

| Module | Bytes | SHA-256 |
|---|---:|---|
| gmcl_rtxdebug_win64.dll | 449,024 | `f99e34e17bdf5f2528d9f614fac5cdf87e3bd6cb4f735a4d0dc1566f926fcd36` |
| gmcl_rtxdebugMain_win64.dll | 421,376 | `7d100993d8cdba4017ab2ff62578edb72758f2e8de58ad8809b5bdb086e8696b` |

[ledger_test.cpp](tests/ledger_test.cpp) and [render_policy_test.cpp](tests/render_policy_test.cpp) compile alone.
[test_lua_safety.py](../../../../../tools/tests/test_lua_safety.py.md) runs both, checks the patch's two sides and, with
the built modules, lets Lua come back into them from inside their lists; the
[engine-lines record](../engine-lines/builds.json) names the two files the package ships.
