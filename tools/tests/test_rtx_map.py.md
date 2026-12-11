# test_rtx_map.py

Checks the RTX fixes' map interface, `remixlua/rtx_map.lua`
([ADR 0390](../../docs/decisions/0390-the-rtx-fixes-own-map-interface.md)), and that the RTX package neither
carries NikNaks nor stands in for it ([ADR 0389](../../docs/decisions/0389-the-rtx-package-carries-no-niknaks.md)).

- `test_the_interface_answers_alike_from_both_sources`: runs [`rtx_map_harness.lua`](rtx_map_harness.lua.md) in
  LuaJIT (skipped without it), which checks the interface's answers from a stand-in reader and a stand-in NikNaks map.
- `test_the_interface_calls_niknaks_and_never_sets_it`: `rtx_map.lua` assigns neither `NikNaks` nor a field of it and
  never reads NikNaks' version; it lists the NikNaks methods it calls.
- `test_cl_rtx_starts_the_interface`: `autorun/cl_rtx.lua` tries `require("niknaks")` in a protected call, includes
  `remixlua/rtx_map.lua` and calls `RTXMap.Start()`, after the native module is chosen and before `LoadSubAddons()`;
  no trace of ADR 0388's fallback.
- `test_the_server_sends_the_interface`: `autorun/sv_rtx.lua` tries NikNaks in a protected call and sends
  `remixlua/rtx_map.lua` with the client files.
- `test_nothing_in_the_package_stands_in_for_niknaks`: in the fixes part's add-ons no Lua file is named after NikNaks,
  none installs a fallback or calls `NikNaks.CurrentMap`'s methods, and only the files in `NAMES_NIKNAKS` name the
  global `NikNaks` (comments left out).
- `test_the_package_carries_no_niknaks`: no part provides `includes/modules/niknaks.lua`, the fixes part has no
  NikNaks add-on and no `remixlua/niknaks_fallback.lua`.

Usage, from `tools`: `python -m unittest discover -s tests -p test_rtx_map.py -v`. Reads the repository only. Exit
code 0 when every test passes or is skipped.
