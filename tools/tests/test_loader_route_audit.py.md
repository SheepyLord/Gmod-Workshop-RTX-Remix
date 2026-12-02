# test_loader_route_audit.py

Unit tests for the static loader route audit. They build AMD64 PE32+ and I386 PE32 images with code, import
descriptors, thunks, exports and exception entries in a temporary folder under `out\tmp`. The registry tests use
an in-memory stand-in. [Loader route audit](../qa/loader_route_audit.py.md)

```powershell
python -m unittest tools.tests.test_loader_route_audit
```

| Test | What it proves |
|---|---|
| `test_x86_64_layout_prefers_entry` | Both routes pass in the x86-64 layout and entry wins. The layout includes machine and size. WINMM imports by name and by an ordinal-only export are read even with only the first-thunk table |
| `test_default_layout_and_renamed_callers` | A root executable selects launcher. Eligible callers in both folders are listed, including a renamed one. One marker is insufficient, the launcher itself causes no early-import warning, and the game DLLs are found in `garrysmod\bin\win64` |
| `test_entry_checks_belong_to_one_executable` | Two entry candidates cannot supply each other's prerequisites. An entry in data fails. An eligible `bin\win64\gmod_win64.exe` with 14 bytes left passes and one with 13 fails |
| `test_direct_and_indirect_jumps` | A backward `E9`, a RIP-relative `FF 25` through a preferred-base VA and a mixed chain reach the expected RVA. Coverage counts exactly the 14 bytes left from an interior target and the report flags the proxy's entry-start requirement |
| `test_jump_chain_bounds` | Eight jumps pass the audit with a proxy warning. Nine jumps, a loop, an external direct or indirect target, a truncated pointer slot and a jump into data fail |
| `test_short_or_missing_exception_entry` | A covering entry with 13 bytes left fails even beside another entry. Its end is exclusive, and a target without an entry has zero bytes of coverage |
| `test_missing_or_forwarded_launcher_export` | An absent or differently cased export fails. A forwarded export is distinguished from local code |
| `test_both_proxies_need_a_static_import` | A delay-only WINMM import, a launcher importing only `WS2_32.dll` and a delay-only WSOCK32 import all fail their respective start-up checks |
| `test_missing_proxy_names_and_ordinals` | Function names match case-sensitively. Each proxy uses its own ordinal list. Missing named and ordinal imports are reported, including a delayed symbol. A valid launcher still takes over if only entry fails |
| `test_32_bit_executables_and_launcher` | I386 executables with both markers satisfy neither route. The layout still reports their machine. An I386 launcher fails even with an AMD64 caller |
| `test_same_folder_import_is_only_a_warning` | A caller's same-folder static dependency on WSOCK32 is named. Delayed imports on either side and DLLs in the other folder are excluded. The launcher remains available |
| `test_known_dlls_gate_each_route` | The native read-only registry view is requested. Listed names and DLL values veto the corresponding routes independently. A failed registry read returns 2 |
| `test_cli_exit_codes_and_formats` | The real CLI returns 0 or 1 for completed verdicts in text and JSON. Bad usage, a missing root, an out-of-image directory or a truncated launcher returns 2 with a JSON error |

**Inputs** are the generated files and the repository's two proxy export inventories. **Output** is the
`unittest` result. **Side effects** are temporary fixture files under `out\tmp`, removed after each test.
**Exit codes** are 0 when all tests pass and 1 on a test failure or error.
