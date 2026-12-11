# niknaks_compare.py

Compares the two files [niknaks_probe.lua](niknaks_probe.lua.md) writes for one map: what NikNaks answered and what
the RTX fixes' own map reader answered ([ADR 0388](../../docs/decisions/0388-the-rtx-fixes-read-the-map-without-niknaks.md)).

```powershell
python tools\qa\niknaks_compare.py <game>\garrysmod\data\niknaks_probe\gm_construct-niknaks.json <game>\garrysmod\data\niknaks_probe\gm_construct-fallback.json
```

| Option | Meaning |
|---|---|
| `--tolerance` | Relative tolerance under which two numbers count as equal (default 0.001) |
| `--limit` | How many differences to print (default 200) |

Prints the number of differences, each with its path in the probe's record and both answers (cut at 300 characters),
the errors either side raised, and the milliseconds each timed call took on both sides. The timings, versions,
sources and errors are not compared.

**Reads** the two JSON files. **Writes** nothing. **Exit:** 0 when the answers agree, 2 when they differ, 1 on a bad
argument or file.
