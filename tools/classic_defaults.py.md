# classic_defaults.py

Writes the companion's table of classic RTX settings,
[`companion/nativeloader/lua/nativeloader/classic_defaults.lua`](../companion/nativeloader/lua/nativeloader/classic_defaults.lua.md).
The values are what a classic RTX install saved for the RTX add-ons' console variables; the table in
the repository holds those of the user's classic install (`GarrysMod_RTX_c`, read on 2026-10-28). The
companion applies them once as first-run defaults
([ADR 0020](../docs/decisions/0020-classic-rtx-settings-as-defaults.md)).

`GarrysMod_RTX_c` holds this project's implementation since 2026-10-30 (AGENTS.md rule 1): it is no
longer a classic install, and reading it would take this project's own settings for the classic ones.
So there is no default reference. The checked-in table is the record; regenerate it only from a
preserved copy of a classic install (its `garrysmod\cfg`), for example a legacy fixture prepared under
`out\`.

```powershell
python tools\classic_defaults.py --reference <classic install>              # regenerate the table
python tools\classic_defaults.py --reference <classic install> --check      # exit 1 when the table is out of date
python tools\classic_defaults.py --reference <classic install> --version 4  # a new table version: players get the values once more
python tools\classic_defaults.py --refilter                                 # no install: the table again from itself, without what is left out now
```

## Inputs

- `--reference` (required): a classic install; its `garrysmod\cfg\client.vdf` and `server.vdf`, where
  GMod x64 keeps the values of Lua console variables. Read only.
- Which variables: names starting `rtx_` (the RTX fixes), `mhrtx_` (the Model Hotloader's RTX options),
  `brrtx_` (gm_br_rtx), `r_hwskin`, `r_eyes_hwskin` and `r_forcehw` (the fixes' skinning options).
  Debug switches are left out, and so is `rtx_glass_*`: the classic install saved those names for
  Glass-Rewrite-Remix, where they meant something else. Applied to this package's glass (until 2026-12-24)
  they gave every new player windows that broke at a walk (80 units a second) and shards at twice the speed.
  Left out as well is everything of RTX Water (`rtx_water_`): the classic install had its splashes off,
  its waves and splashes three times as strong and a refraction of 1.099, and every new player got that. RTX Water starts
  with its own defaults now, and moves players who still hold the old set to them once (`W.MoveOldDefaults` in its
  `cl_core.lua`; ADR 0540).
- `--refilter`: reads the table at `--out` instead of an install and writes it again with today's choice of names. The
  header keeps the install and the date. The version is not raised for a name that goes: nobody has to get anything again.

## Output

The Lua table (`return { version = N, client = {...}, server = {...} }`), sorted by name, with a
header naming the source and date. It is rewritten only when its content changes (the date line is
not compared). Prints the path and the counts.

A name saved in both files goes in the client table only. In single-player the client and the server
share one variable of each name, and the client's saved value is applied last, so the client's value
is the one the classic install plays with. Its `server.vdf` keeps stale copies of three: `rtx_pseudoplayer`,
`rtx_pseudoweapon` and `rtx_disablevertexlighting` are `1` there and `0` in `client.vdf`. Applying
them from the server table (version 2, through `nativeloader_rtx_defaults_server`) brought the pseudo
player back: the player's own model drawn in first person. Version 3 leaves them out of the server
table and applies the corrected values once more.

## Exit codes

0 on success (and with `--check` when up to date); 1 without `--reference`, when a reference file is
missing, or with `--check` when the table differs.
