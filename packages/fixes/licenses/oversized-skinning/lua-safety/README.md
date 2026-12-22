# Nothing held while Lua may run, and text only in its option's form

[lua-safety.patch](lua-safety.patch) is the twenty-sixth native patch to the GPL-2.0 RTX fixes. It follows
[rigid-hardware](../rigid-hardware/README.md), whose `source` tree is `e3480b603c39a57c2036cfbfa421c019aeb21745`. The twenty-six patches
produce `55a535c4572a5e96b1a915d03b3bd1ccdf29060d`. [CI pins](../../../../../tools/ci/pins.json) · [Licence](../COPYING) ·
[ADR 0454](../../../../../docs/decisions/0454-nothing-of-a-modules-state-held-while-lua-runs.md) ·
[Report](../../../../../docs/handover/security-fixes-report.md)

The security review of 2026-12-21 found two kinds of fault in this module, and this patch closes both.

## Remix options from Lua

`RemixConfig` lets Lua set only the options the RTX package's own Lua sets
([ADR 0234](../../../../../docs/decisions/0234-what-a-server-a-workshop-item-and-lua-may-reach.md)). An option whose value is
text took any text. Now ([remix_option_policy.h](source/remix_option_policy.h)):

- A value is one line of plain text: no byte below 0x20, no 0x7F, no quotation mark. (A zero byte ends the text before
  the check. What follows it reaches neither the check nor the runtime.) A hash list may also hold tabs and line ends
  between its hashes, as before: it holds nothing else, and the runtime writes it anew from the hashes.
- An option name holds only letters, digits, dots and underscores.
- Each allowed option of text has a form of its own (`TextRule`): hash and colour for `rtx.legacyEmissiveColorsString`,
  hash and number for `rtx.legacyEmissiveIntensitiesString`, pairs of hashes for `rtx.gmod.eyeWhiteAliases`. The
  regression holds the runtime's whole list of options against this, so an option of text cannot be allowed without one.
- `SetUpscaler`, `SetDenoiser` and `SetReflectionUpscaler` ask the policy too
  ([config_lua_bindings.cpp](source/remixapi/config_lua_bindings.cpp)).

## State held while Lua may run

Pushing a string, a table, a vector or a C function onto Lua's stack can take a step of its garbage collector, and
finalizers are Lua functions. Reading a material can run Lua as well: its proxies start at its first use, and
`matproxy.Add` makes those Lua functions. A function that holds a pointer into the module's state over such a call can
find that state gone. This module is built with `/EHsc`, so a Lua error that passes a C++ frame skips its destructors.

- `RTXMapReader` ([map_reader_lua.cpp](source/map_reader_lua.cpp)): the map is shared. Each answer that pushes anything
  but numbers holds its own share, taken in a frame no Lua error passes (`build`), and is built in a protected call; the
  error is raised again after the share is released. The other functions copy what they need first or push only numbers.
  Arguments are read before. `Load` builds the new map apart and makes it the module's at the end, so a reader function
  that calls `Load` or `Unload` changes nothing in the map being read.
- The texture tracker ([d3d9_texture_tracker.cpp](source/d3d9_texture_tracker.cpp), [cache_walks.h](source/cache_walks.h)):
  while a hook or a scan goes over its cache, a request to clear it, or a material's part of it, waits until the walk
  ends. The two scans go over copies.
- `ReconcileHashCategories` ([auto_categorisation.cpp](source/material_pipeline/auto_categorisation/auto_categorisation.cpp))
  finds its entry again after reading the materials.

## Complete files

| File | Change |
|---|---|
| [remix_option_policy.h](source/remix_option_policy.h) | `PlainLine`, `PlainName`, `TextRule` and the three forms; `HashListValue` on the same helpers |
| [remixapi/config_lua_bindings.cpp](source/remixapi/config_lua_bindings.cpp) | The three shortcuts ask the policy |
| [map_reader_lua.cpp](source/map_reader_lua.cpp) | The shared map, protected answers, `Load` apart |
| [cache_walks.h](source/cache_walks.h) | New: which requests wait for the end of a walk |
| [d3d9_texture_tracker.cpp](source/d3d9_texture_tracker.cpp), [d3d9_texture_tracker.h](source/d3d9_texture_tracker.h) | `Walk` in the SetTexture hook's locked body and the two scans |
| [auto_categorisation.cpp](source/material_pipeline/auto_categorisation/auto_categorisation.cpp) | The entry found again |
| [remix_option_policy_test.cpp](tests/remix_option_policy_test.cpp) | Control characters and quotation marks for every kind of option, each text option's form, the names; `--verdicts` takes `name=value` |
| [map_reader_lua_test.cpp](tests/map_reader_lua_test.cpp), [fake_lua.h](tests/fake_lua.h), `tests/sdk/` | Every function of `RTXMapReader` with a stand-in Lua whose finalizer unloads the map, loads another or raises an error at each call that may collect: whole answers from one map, every map released |
| [cache_walks_test.cpp](tests/cache_walks_test.cpp) | The requests that wait, and their order |
| [open_fixture](tests/open_fixture/host.cpp) | A scenario for the built debug modules: Lua that comes back into the module from inside its lists ([debug module's patch](../../rtxdebug/lua-safety/README.md)) |

## Built modules

Built with `tools/ci/build_modules.ps1 -Only fixes,fixes-classic` at the recorded settings of the
[optimised build](../optimised-build/README.md) (`Release` with the full-PDB property sheet), the twenty-six patches
checked against `fixes.patched_tree`:

| Module | Bytes | SHA-256 |
|---|---:|---|
| gmcl_RTXFixesBinary_win64.dll | 1,966,080 | `5b519aadf6029d057bb4da4c71615c5ce6f16a288a1cd52d99cfe6ccfecd46e1` |
| gmcl_RTXFixesBinaryMain_win64.dll | 1,958,400 | `0ecfcda000abcb7ff7b91a9f7eb01cb45340cd70f54b32a943e132ff247b3aea` |

The [offline test](../../../../../tools/tests/test_lua_safety.py.md) checks the complete files against both sides of the
patch and compiles the regressions with MSVC; [test_lua_guards.py](../../../../../tools/tests/test_lua_guards.py.md)
runs the option policy's.
