# check_pack.py

Checks a staged Workshop content pack before it is uploaded. **Read only**: it writes nothing (it runs
`nlctl manifest` and `nlctl verify`, which only read).

It turns the mistakes of the earlier packs into checks, so the next pack is right the first time:

| Area | Checks |
|---|---|
| Names | `mmdhl_<n>` and `pbr_<n>` with the same `<n>`, package id `<n>-rtx`. The user's naming rule (2026-11-08) through [model_names.py](model_names.py.md): a game, version, author or rating tag in a folder name or the package id (`mmdhl_alf_2_0`, `pbr_chisa_wuwa`, `alf-2-0-rtx`), in the archive title or the Hotloader package title (`Alf 2.0 RTX (...)`), or any such tag or a pack word in a display name (`鸣潮-千咲`, `阿芙2.0`, `Chisa RTX`) is an error; so is a game named in the description |
| Model Hotloader package | one `data_static\mmdhl\packages\<32 hex>.json`; the rules `workshop.lua` `ValidatePackage` applies on install (format, version, id, install mode, items; the install mode must be `workshop`, and a demo pack or a library
`folder` is an error, the user's rule of 2026-11-21; file entries, per-kind size limits, packet bounds, the 256x expansion bound, 16 GB in all); every listed `.dat` present with its packed size; unlisted `.dat` files; the package title's tags; per model: the display name's tags, a plain ASCII display name (an error otherwise, a placeholder too: the Evernight and March 7th pack shipped 長夜月 and 三月七, R5; both a warning for a model given to `--keep-name`), the default bodygroup preset (presets as an array, no valid default, a default named `1`), a terms-of-use record (an error without one: March 7th went out without, R5), terms that mention restrictions (Evernight: 禁止二配). `--deep` unpacks every packet (Windows `cabinet.dll`) and compares its SHA-256 |
| Remix mod | `mod.usda` and every layer reached from it, read by [usd_refs.py](usd_refs.py.md): sub-layers nested to any depth (a port of several classic mods, [port_classic_mods.py](port_classic_mods.py.md)), references to model layers, and binary crate layers (`.usd`, whose asset paths it reads from the token table: Safehouse's Poly Haven models). A `mod.usda` without sub-layers that holds the material overrides itself, as a converted Astra companion's does, is the one layer. Every relative reference of every layer (`../textures/...` from a character layer in `models/`, `./textures/...` from a map remaster's root layer) present and inside the mod (a DDS no loose file holds may be in a `.usdz` texture archive at the mod's top, [texture_archives.py](texture_archives.py.md), ADR 0340: counted as present, and archived textures no layer references are counted); other references only `.mdl` shaders (a shader file beside the layer that names it counts as used); `@@` (no texture) is not a reference; every file Remix data and an ASCII path (what a content package may deploy); files no layer references. `--hashes-json` (repeatable): each live hash rpai recorded has a material in the mod; a sheet with maps but no material for its hash is an error; predicted-only parts and sheets without maps (left to Remix, or covered by another character's layer on this machine only) are warnings |
| Archive | the GMAD header (type one of GMod's, at most two tags, a tagged title is an error: `gmpublish create` makes it the Workshop title and `update` never changes it); `native/manifest.json` content only (kinds `lua-addon` and `root-files`, no payload or native settings, root files under `rtx-remix/mods` and `garrysmod/addons`), the staged folders among its root files, over 4 GB; then `nlctl manifest` and `nlctl verify` |
| Icon | a 512x512 baseline JPEG (what worked for gmpublish); over 1 MB |
| Description | names the RTX package 3829070317 (an error otherwise) and the loader; says GMod itself cannot mount the item; names no game (an error: `Chisa (Wuthering Waves)`); no straight double quotes (PowerShell 5.1 drops them when it passes the text as an argument); at most 8000 bytes |

```powershell
$B = '<repo>\out\packages\robin'
python -I scripts\check_pack.py $B --hashes-json "$env:USERPROFILE\.rpai\work\robin_f9c3e4b4\hashes.json" --deep
python -I scripts\check_pack.py --addon "$B\mmdhl_robin" --mod "$B\pbr_robin"     # before the archive exists
python -I scripts\check_pack.py "$B\..\guinaifen" --deep --keep-name 1c2ed2fc     # an update that keeps her published name
```

## Options

| Option | Meaning |
|---|---|
| `build` | a build folder (`out\packages\<n>`): one `mmdhl_*` folder (or one with `data_static\mmdhl`), one folder with `mod.usda`, one `.gma`, `icon.jpg`, `description.txt` |
| `--addon`, `--mod`, `--gma`, `--icon`, `--description` | a part given explicitly (wins over the found one) |
| `--hashes-json FILE` | rpai's `work\<key>\hashes.json` of a packed model (repeatable) |
| `--nlctl FILE` | `nlctl.exe`; default: `out\build\win64-release` (or `win64-debug`) `\loader\cli\nlctl.exe` in a folder above the archive, which finds the main checkout's build from `out\packages\<n>` and from a worktree's `out` |
| `--deep` | unpack every Model Hotloader packet and compare its SHA-256 (Windows) |
| `--keep-name ASSET` | a model (8 to 64 hex digits of its asset id, as the `model <id8>` lines print it) whose published display name the user keeps: its non-ASCII, placeholder or tagged name is a warning, not an error (repeatable). Only for an item whose name the user explicitly kept: Guinaifen, `1c2ed2fc` (the user kept `Guinaifen (桂乃芬)`, 2026-11-01; it carries no tag). Players who installed the model keep its library name anyway; new installs get the kept name |

An add-on folder without `data_static\mmdhl` (a map remaster's Lua) is checked as a plain add-on: no
Hotloader checks and no `mmdhl_`/`pbr_` naming rule.

## Output and exit codes

`ok`, `WARN` and `ERROR` lines grouped by area, then `<e> errors, <w> warnings`. Exit 0 with no errors
(warnings allowed: read them, several must go into the report to the user); 1 with errors; 2 bad
command line. Standard library only; runs with `python -I` (it puts its own folder on `sys.path` for
`model_names.py`). Tests: [test_names.py](test_names.py.md) (the name checks).

## Verified (2026-10-31) on the three published packs

| Pack | Result |
|---|---|
| Robin (`out\packages\robin`, `--deep`) | names, Hotloader package, mod, archive, nlctl and icon pass; warnings: six parts with predicted hashes only, and sheets with no material of their own; error: the description does not name 3829070317 (written before this rule) |
| Robin's first build | 3 errors (the PMX's rating tag in the add-on folder, the mod folder and the package id), warnings for the tag in the title, the name and the PMX's English name, presets as an array with default `1`: everything the user had changed |
| Guinaifen | passes apart from the description; warns that English readers see the PMX's English name, the PMX editor's default, for `Guinaifen (桂乃芬)` |
| Evernight and March 7th (`--deep`) | passes apart from the description; warns about Evernight's terms (禁止二配), the non-ASCII 三月七, seven predicted-only parts, and two sheets (bq.png, inmon.png) with no material of their own; `--deep` also unpacked every packet Model Hotloader's own exporter wrote |
| Guinaifen's C-16 update (2026-11-02, `--deep --keep-name 1c2ed2fc`) | 0 errors, 4 warnings: the kept name, two predicted-only parts (颜赤.png, baisiwa.png), Body.png left to Remix. Without `--keep-name` the name is its one error; a value that is not hex exits 2 |

On 2026-11-12, with `usd_refs.py` reading the layers, on the two ported map packs (no add-on):

| Pack | Result |
|---|---|
| Pool Day RTX (`out\packages\pool-day-rtx`) | 0 errors; the names, the archive (74 members, `nlctl manifest` and `verify`) and four layers nested two deep (`Poolday/replacements`: 20 materials, 62 files, 346 MB; the mirror fix; the water fix and its material layer) pass; warning: no `icon.jpg`. The old check saw only the three nested `mod.usda` files (as one "texture") and called 66 files (347 MB) unreferenced; on the classic `Poolday` folder it gave 44 errors, most of them the `@@` misreading |
| Safehouse RTX (`out\packages\safehouse-rtx`) | 0 errors; `changes`: 60 materials, 193 files, 2459 MB; 13 binary (crate) layers with every reference present, 14 files, 313 MB; warning: no `icon.jpg`. The old check gave 116 errors (text runs from `@@` to the next `@`) and called 220 files (2796 MB) unreferenced |

These results predate the naming rule of 2026-11-08: under it, Robin's first build's R18 title and
display name are errors too, and a description written with the old template (`<Name> (<game>), ...`)
fails until the game is taken out.

## Provenance

New in this skill (2026-10-31), written by Claude for this user from the failures of the Guinaifen,
Robin and Evernight sessions; the naming rule's checks added 2026-11-08. Not third-party code.
