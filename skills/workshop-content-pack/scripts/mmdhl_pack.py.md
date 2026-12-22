# mmdhl_pack.py

Builds a **Model Hotloader Workshop package** as an add-on folder (`mmdhl_<n>`), offline, from a
Model Hotloader cache. mmd-remix-pbr's `hotloader_export.py` does it through the running game with Model Hotloader's
own exporter. Use this one when the game is not running, or when the package needs a display name, a preset name or a
title the library or that script does not give.

The folder is the `--addon` input of the repository's `tools\package_content.py`. Its format is in
[../references/model-hotloader-package.md](../references/model-hotloader-package.md).

```powershell
$cache = '<field install>\garrysmod\data\mmd_hotloader'
python -I scripts\mmdhl_pack.py $cache <id8> "$B\mmdhl_<n>" "<Name> (Model Hotloader + RTX PBR)" "<Name>" "SheepyLord" `
  "$B\description.txt" --default-preset-name Default

# two characters in one package:
python -I scripts\mmdhl_pack.py $cache <id8> "$B\mmdhl_<n1>_<n2>" "<title>" "<Name 1>" "SheepyLord" `
  "$B\description.txt" --item "<id8 of the second>=<Name 2>"

# a character and a weapon, a static prop of Model Hotloader's props library:
python -I scripts\mmdhl_pack.py $cache <id8> "$B\mmdhl_<n>" "<title>" "<Name>" "SheepyLord" `
  "$B\description.txt" --prop "<prop id8>=<Name>'s Sword"
```

## Arguments

| Argument | Meaning |
|---|---|
| `cache` | `<game root>\garrysmod\data\mmd_hotloader` of the install that holds the import. Read only |
| `asset` | the model's asset id: 64 hex digits or a unique prefix of 8 or more (`rpai` keys end in the first 8) |
| `out` | the add-on folder to write. Name it `mmdhl_<n>`, lowercase ASCII, the character's name only. Must not exist |
| `title` | the package title Model Hotloader shows; at most 128 bytes: `<Name> (Model Hotloader + RTX PBR)` |
| `name` | the model's display name in the library; at most 100 bytes. The character's own name in plain ASCII: Model Hotloader shows English readers the PMX's English name instead of a non-ASCII one |
| `author` | at most 128 bytes |
| `description_file` | UTF-8 text (a BOM is fine), at most 8000 bytes |
| `release_json` (optional) | JSON with `release` and `build` for the manifest's `generator`. Default: `<game root>\garrysmod\lua\bin\mmdhl-native-release.json` beside the cache, which the loader deploys from the RTX package. Installers do not check it |
| `--item ASSET=NAME` | another character in the same package (repeatable) |
| `--prop ASSET=NAME` | a static prop of Model Hotloader's props library in the same package (repeatable), after the characters as the export dialog lists them: its bundle `<cache>\static\assets\<id>.gmdl`, by id or a unique prefix of 8 or more. A character's weapon or a held object goes in this way: Model Hotloader imports a non-character model as a static prop |
| `--model-key ASSET=KEY` | a permanent key for a character (repeatable), by which an update finds the model it replaces (ADR 0278). Give one when a source filename is missing, shared by several characters or expected to change, and keep the same key (`172`, say) when the character gets a new asset id. Keys are unique within a pack, ignoring case; a duplicate key or an asset outside the package is refused before anything is written |
| `--tag TAG` | `addon.json` tag, at most two of GMod's (default `cartoon`) |
| `--default-preset-name NAME` | rename the library's default bodygroup preset (only that one). The environment variable `MMDHL_DEFAULT_PRESET_NAME` does the same |
| `--keep-title` | the title is the user's own choice, said in words: a game or other tag in it is printed as a note instead of refused. Model Hotloader's library shows the title as the package's folder under Workshop models, and the user may want a pack of one game's characters called after the game (2026-11-20). Names and the folder are still checked; never pass it on your own |
| `--replace` | replace an earlier package folder at `out` (refused for any other folder) |
| `--allow-game-install` | allow `out` inside a game install. Only when the user asked for that |

The package is always a Workshop package (`install: "workshop"`, no `folder`; the user's rule of 2026-11-21, no
exceptions; [pitfalls.md](../references/pitfalls.md), 37). There is no option for another mode, and `check_pack.py`
refuses a package edited to one.

## Names (refused before anything is read or written)

The user's rule (2026-11-08): a model's recorded name is the character's own name only. Before it
touches the cache, the script passes the title, the item name, every `--item` and `--prop` name, the default
preset name (`--default-preset-name` or `MMDHL_DEFAULT_PRESET_NAME`) and the `out` folder's name
through [model_names.py](model_names.py.md). A game, version, author, rating or format tag, a pack word in an item
name or such a tag in the folder name ends the run with exit 1 and one `error:` line per name on stderr. Give the
character's name as the user uses it. The one exception is a title the user named themselves (`--keep-title`).

## What it reads

Per character, from the cache: `assets\<id>\manifest.json` and `model.bin`, every
`textures\<sha256>.png` the manifest's materials name (`base`, `sphere`, `toon`), the library entry
`library\<id>.json` (spawn settings and bodygroup presets; required), and when present
`terms\<id>.json`, `fit_overrides\<id>.json` and `arms\<id>.json`. That is the file set Model
Hotloader's exporter takes (`sharedManifest(..., sourceOnly=true)`): generated archives such as
`materials-v5.gma` are never shipped, every player's game rebuilds them.

Per static prop (`--prop`): its bundle `static\assets\<id>.gmdl` alone (mesh, collision and textures in one
file, whose SHA-256 is the id; a bundle that does not hash to its name is refused), the spawn settings of
its props library entry `static\library\<id>.json` when there is one (a fresh import has none), and its
terms record `terms\<id>.json`. That is the item Model Hotloader's export dialog makes
(`workshop_export.lua` `propItem`, `packages.cpp`); installers accept a static item only as exactly that
one file hashed as its id (`workshop.lua` `ValidatePackage`), up to 2 GiB.

## What it writes

Only `out` (built as `<out>.partial-<pid>` beside it, then renamed into place):

- `addon.json`: `{"title", "type": "model", "tags", "ignore": []}`;
- `data_static\mmdhl\packages\<32 random hex>.json`: the package manifest;
- `data_static\mmdhl\files\<sha256>.dat`: one MMDPACK2 packet per distinct file (textures that
  several models share are stored once).

Every packet is unpacked again with Windows' `Decompress` and compared with the file's SHA-256 before
it is written. Settings are reduced as Model Hotloader reduces them: presets written as a JSON array
(`util.TableToJSON` does that for presets named `"1"`, `"2"`) become named presets, the default becomes
a string, the terms record keeps the keys and limits of `terms.lua` (`ForPackage`), a fit loses who
saved it, arm parts are cleaned as `CleanArmsParts` does. Inputs are checked against the exporter's
and installers' limits (texts, tags, 4 MiB manifest, per-file and 16 GiB total limits).

Output: one line per character (with its `bodygroups:` line) and per static prop, one line per packed file
(`<sha256 prefix> <raw bytes> -> <packed bytes>`), notes, and a JSON summary last (`package`, `files`,
`blobs`, `raw`, `packed`, `folder`, `generator`, `items` with each item's `kind`).

## Side effects and safety

- Writes nothing but `out`. Refuses an `out` inside the cache, or inside a game install (a folder with
  `garrysmod\` and `gmod.exe`) unless `--allow-game-install`.
- Each run makes a new random package id, as Model Hotloader's exporter does. Harmless for players.
- Windows only (`cabinet.dll`). Runs with `python -I` (standard library only); it puts its own folder
  on `sys.path` for `model_names.py`. It does not carry VRM licence records.

## Exit codes

0 built; 1 refused or failed (a tagged name, or another reason, on stderr; nothing left behind);
2 bad command line.

## Tests

[test_names.py](test_names.py.md) (the name refusal) and, run by the gate,
[test_mmdhl_pack_props.py](../../../tools/tests/test_mmdhl_pack_props.py.md) (a character and a static prop packed from
a synthetic cache). Two published packs were packed again byte for byte, one of them the export of Model Hotloader's own
exporter (2026-10-31). A pack of ten characters and eleven static props, imported offline, packed to 21 items and
unpacked again to every SHA-256 (2026-11-19); a pack with props was not installed in a game when this was written.

Written by Claude for this user; not third-party code.
