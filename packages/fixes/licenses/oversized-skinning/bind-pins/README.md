# The bind cache pins scene materials only

[bind-pins.patch](bind-pins.patch) is the twentieth native patch to the GPL-2.0 RTX fixes.
It follows [hook-entry](../hook-entry/README.md), whose `source` tree is
`aacbae120bdb5207050bad7e4214f91b38ae8394`. The twenty patches produce
`69a0c30e59c7a63c74e427d931b6d8ccff17e6bc`. [CI pins](../../../../../tools/ci/pins.json) · [Licence](../COPYING)

The [bind cache](../bind-cache/README.md) (the eighteenth patch) held a reference on every precached material it saw,
until the material left its 2,048 slots or the map ended. That included the menu's, the HUD's and web panels'
generated materials: avatar images, HTML panels and the VGUI texture dictionary's `__vgui_texture_*`. Their owners
delete them while the game runs; the held reference made those deletes do nothing, so the materials and their
textures stayed in memory, and a texture whose owner had freed its regenerator could be reloaded later through freed
memory (the native loader's code validation of 2026-12-01, finding F1).

Now a material in the VGUI texture group, or with a non-scene name (`MaterialFilter::IsNonSceneMaterialName`:
`__*`, `vgui/`, `gui/`, `engine/`, `spawnicons/`, `console/`), is never pinned. Such a material is never
pipeline-eligible, so its facts follow from its name's text and its group: each thread keeps them in a 256-slot
table keyed by the object, the exact text and the group's answer, which holds no reference. Its `$basetexture2` is
checked without pinning the texture either. Scene materials keep the eighteenth patch's pins unchanged.

The patch also ends a debug line of the identity check with a newline instead of a literal `\n` (finding F3).

## Complete files

| File | Change |
|---|---|
| [bind_decision_cache.h](source/bind_decision_cache.h) | `TextFacts<Object, Facts, Count>`: facts by object, exact name text and one flag, no reference counting; `PinnedMaterial(vguiGroup, nonSceneName)` |
| [d3d9_texture_tracker.cpp](source/d3d9_texture_tracker.cpp) | `ReadMaterial` reads a material that may not be pinned from the thread's `TextFacts` and says whether it pinned; `SetCurrentMaterial` checks such a material's `$basetexture2` with `HasLiveTexture` (`LiveSampler`'s answer without a texture pin); a new epoch clears the thread's table; the identity-check line ends in `\n` |
| [bind_pins_test.cpp](tests/bind_pins_test.cpp) | The pin rule; a deleted and recycled object, its name buffer reused with other text, read again; the flag in the key; a null name; 64 objects in four slots, none retained; `Clear` |

## Built module

Built with `tools/ci/build_modules.ps1 -Only fixes` at the recorded paths and settings of the
[optimised build](../optimised-build/README.md) (`Release` with the full-PDB property sheet), the twenty patches
checked against `fixes.patched_tree`. The DLL is 1,845,760 bytes, SHA-256
`04c1e4204e84a92e4409ab42b257addcc59e3b7593350c105cc86941e058af93`.
The matching full PDB is 24,268,800 bytes, SHA-256
`9d0729210e3258f012e44071d3dad415b58d4637ea3cc364750a3ebaa026c90b`.
It is not part of the package; a rebuild at the recorded paths gives one that describes this code.

The [offline test](../../../../../tools/tests/test_bind_pins.py.md) checks the complete files against both sides of
the patch, the tracker's use of the rule, and compiles the regression with MSVC.
