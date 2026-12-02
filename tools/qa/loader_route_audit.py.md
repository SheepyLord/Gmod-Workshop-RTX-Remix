# loader_route_audit.py

Run this after a Garry's Mod update to check whether the install supports either start-up route in the two-file
loader. It reads the game's PE files and the proxy export lists with the Python standard library. An install can be
audited before either proxy has been installed. [Two files, two routes](../../loader/proxy/README.md)

```powershell
python tools\qa\loader_route_audit.py --game "<SteamLibrary>\steamapps\common\GarrysMod"
python tools\qa\loader_route_audit.py --game "<game root>" --json --windows
```

| Argument | Meaning |
|---|---|
| `--game <game root>` | The existing game folder containing the executable or its `bin\win64` folder |
| `--json` | Print the checks, evidence, route verdicts and selected route as one JSON object |
| `--windows` | Also read the native 64-bit view of `HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\KnownDLLs` through `winreg`. A matching value name or DLL filename disables the route that needs that proxy |

## What it checks

- **Layout.** The machine type and file size of `bin\win64\gmod.exe` and the root's `gmod_win64.exe`, wherever
  present. The report lists every copy of `client.dll` and `lua_shared.dll` in `bin\win64` and
  `garrysmod\bin\win64`. These rows describe the layout and carry no weight in either route verdict.
- **Entry route.** At least one of `gmod.exe` and `gmod_win64.exe` in `bin\win64` must be an AMD64 PE32+
  executable with a static `WINMM.dll` import. Its entry RVA must lie in an executable section with at least
  14 bytes from that address to `SizeOfImage`. Each candidate must pass all its own checks.
- **Launcher route.** The AMD64 `bin\win64\launcher.dll` must statically import `WSOCK32.dll` and export
  `LauncherMain`. The audit follows up to eight leading `E9 rel32` and `FF 25 rel32` jumps inside the image.
  The latter reads a 64-bit pointer at the RIP-relative slot and subtracts the preferred image base. The report
  gives the export RVA, the visited RVAs, and the resolved address. Bytes available are the covering exception
  entry's exclusive end minus that address. One entry must provide all 14 bytes. A forwarded export, a cycle,
  an external target or a missing entry fails the code check.
- **Proxy exports.** Both routes require a static import descriptor for their proxy. The report also identifies
  delay imports. Every named or ordinal import of that DLL, including any delayed symbols, is checked against its
  own inventory. Function names are case-sensitive. `#115 (WSAStartup)` denotes an import by ordinal with the
  corresponding name in the inventory. Ordinal-only exports and aliases are supported.
  [WINMM inventory](../../loader/proxy/generated/exports.json) and [WSOCK32 inventory](../../loader/proxy/generated/wsock32/exports.json)
- **Launcher callers.** The game root and `bin\win64` are searched for AMD64 executables containing both ASCII
  strings `launcher.dll` and `LauncherMain`. Every match is listed. At least one is required. For each, the
  audit inspects DLLs it imports statically that exist in its own folder, excluding the intended launcher itself.
  A direct dependency with a static `WSOCK32.dll` import gets a warning naming the caller and the dependency.
  The caller strings and the warning are static evidence. Which copy actually maps first is a runtime observation.

The current proxy's `past_jumps` follows two jumps, and `function_spans` requires an exception entry starting at the
resolved address. An image that passes the audit's coverage check with a longer chain or an interior target gets
a warning identifying the difference. [Proxy implementation](../../loader/proxy/bootstrap.cpp)

## Output and exit codes

Each fact has an `ok` or `not ok` result and its evidence. An advisory result prints as `warning` and leaves route
selection to the required checks. The last three lines give both verdicts and the overall result. When both routes
are available, the entry route takes precedence. In JSON, `entry` and `launcher` each contain `checks`, `available`
and `reason`. The top-level `selected_route` is `"entry"`, `"launcher"` or `null`. RVAs and byte counts are integers.

| Exit | Meaning |
|---|---|
| 0 | At least one route is available |
| 1 | The audit completed and neither route is available. Missing route files in an existing root count here |
| 2 | Invalid arguments, an unreadable input or malformed PE data. Text errors go to standard error. JSON errors produce one object with an `error` field on standard output |

**Inputs** are the game files, the two repository export lists and, with `--windows`, the KnownDLLs key.
**Side effects** are none. Output goes to the console. [Unit tests](../tests/test_loader_route_audit.py.md)
