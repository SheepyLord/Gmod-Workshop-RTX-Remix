# rtx_map_compare.py

Compares the answers of the RTX fixes' map interface from two sources
([ADR 0390](../../docs/decisions/0390-the-rtx-fixes-own-map-interface.md)), as
[`rtx_map_probe.lua`](rtx_map_probe.lua.md) wrote them, usually NikNaks' and the fixes' own reader's on the same map.

```powershell
python -I tools\qa\rtx_map_compare.py <game>\garrysmod\data\rtx_map_probe\gm_construct-niknaks.json <game>\garrysmod\data\rtx_map_probe\gm_construct-reader.json
```

| Input | |
|---|---|
| `first`, `second` | The two JSON files |
| `--limit N` | Differences shown per section (default 8); every difference is counted |

Text that reads as a number is compared as a number (NikNaks gives numbers where the map has text), and numbers within
0.01 or 0.1 % count as equal. The `source` and `seconds` fields are not compared. Prints `<map>: N difference(s)`, then
per section (`entities`, `surfaces`, `displacements`, `places`, ...) its count and the first differences with both
values.

Exit codes: 0 the answers are the same, 1 they differ, 2 a file could not be read. Reads the files only. Development
tool.
