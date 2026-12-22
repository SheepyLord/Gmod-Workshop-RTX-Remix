# check_pack.py

Checks a staged Workshop content pack before it is uploaded. **Read only**: it writes nothing (it runs
`nlctl manifest` and `nlctl verify`, which only read).

It turns the mistakes of the earlier packs into checks, so the next pack is right the first time:

| Area | Checks |
|---|---|
| Names | `mmdhl_<n>` and `pbr_<n>` with the same `<n>`, package id `<n>-rtx`. The user's naming rule (2026-11-08) through [model_names.py](model_names.py.md): a game, version, author or rating tag in a folder name or the package id (`mmdhl_<n>_2_0`, `pbr_<n>_wuwa`), in the archive title or the Hotloader package title, or any such tag or a pack word in a display name is an error; so is a game named in the description |
| Model Hotloader package | one `data_static\mmdhl\packages\<32 hex>.json`; the rules `workshop.lua` `ValidatePackage` applies on install (format, version, id, install mode, items; the install mode must be `workshop`, and a demo pack or a library `folder` is an error, the user's rule of 2026-11-21; file entries, per-kind size limits, packet bounds, the 256x expansion bound, 16 GiB in all); every listed `.dat` present with its packed size; unlisted `.dat` files; the package title's tags. Per model: the display name's tags; a plain ASCII display name (an error otherwise, a placeholder too; both a warning for a model given to `--keep-name`); the default bodygroup preset (presets as an array, no valid default, a default named `1`); a terms-of-use record (an error without one); terms that mention restrictions; a readme in the terms that names a local drive path (an error: Model Hotloader's readme search also reads the folder above the model, and a model folder inside a pack's folder took the pack's own `README.md`, 2026-11-20; a path in an embedded comment is a warning). Per static prop (a `static` item, labelled `prop`): the same name and terms checks, and that it lists exactly `static/assets/<id>.gmdl`, whose SHA-256 is its id (an error otherwise: the installer refuses the whole package). `--deep` unpacks every packet (Windows `cabinet.dll`) and compares its SHA-256 |
| Remix mod: files | `mod.usda` and every layer reached from it, read by [usd_refs.py](usd_refs.py.md): sub-layers nested to any depth (a port of several classic mods), references to model layers, and binary crate layers (`.usd`, whose asset paths it reads from the token table). A `mod.usda` without sub-layers that holds the material overrides itself is the one layer. Every relative reference of every layer is present and inside the mod (a DDS no loose file holds may be in a `.usdz` texture archive at the mod's top, [texture_archives.py](texture_archives.py.md): counted as present, and archived textures no layer references are counted); other references only `.mdl` shaders (a shader file beside the layer that names it counts as used); `@@` (no texture) is not a reference; every file Remix data and an ASCII path (what a content package may deploy); files no layer references |
| Remix mod: layers | **Every text layer read as USD's parser reads it** (`usd_refs.text_outline`, no `pxr`): a `}`, `)` or `]` that closes nothing, a bracket never closed, a prim without its `{ }` body, a string or asset path never closed or the same prim twice is an error, `layer <file> does not parse as USD, line <n>: ...; Remix skips the layer and all <k> materials in it`. Then where its materials sit, as the runtime reads them: a `mat_<hex>` prim anywhere but directly under `/RootNode/Looks`, a `Shader` directly under `/RootNode`, a `Looks` or the root, or a `Looks` or `RootNode` prim inside `/RootNode/Looks` is an error, `layer <file>, line <n>: ... (a material block cut at the wrong place?)` (USD reads such a layer, and Remix never sees the material). Up to three more problems of a layer follow as indented lines. A layer with an error gets no `ok layer` line and its materials do not count for `--hashes-json`. No error: a hash name of fewer than 16 digits (the runtime reads it with `strtoull`), and a material whose shader child is not named `Shader` (it takes the first Shader-typed child). **With the RTX Remix Toolkit installed** (`--toolkit`, below), its Python also opens every layer, text and crate, with Pixar's `Sdf.Layer.FindOrOpen` in one subprocess: `ok USD (the RTX Remix Toolkit's) opened <a> of <b> layers`, USD's own words under a layer the reader already refused, and an error for a layer only USD refuses; a Toolkit that does not run is a warning |
| Live hashes | `--hashes-json` (repeatable): each live hash rpai recorded has a material in the mod; a sheet with maps but no material for its hash is an error; predicted-only parts and sheets without maps (left to Remix, or covered by another character's layer on this machine only) are warnings |
| Archive | the GMAD header (type one of GMod's, at most two tags, a tagged title is an error: `gmpublish create` makes it the Workshop title and `update` never changes it); the manifest content only (kinds `lua-addon` and `root-files`, no payload or native settings, root files under `rtx-remix/mods` and `garrysmod/addons`), the staged folders among its root files; a warning over 4 GB (the Workshop's advice, not a limit); then `nlctl manifest` and `nlctl verify`. The manifest is found as the loader finds it, in either package layout ([ADR 0391](../../../docs/decisions/0391-two-package-layouts.md)): `native/manifest.json`, or `data_static/native-loader-package/<id>/manifest.json` (layout 2, which vanilla Garry's Mod mounts; an `ok` line names it, and its data past 4 GiB, which vanilla Garry's Mod refuses to mount, is a warning). Errors: neither, both layouts, two packages, a layout-2 folder that is not the manifest's id. **Not checked:** a manifest over 1 MiB, which loaders before 1.1.0 refuse (SKILL.md, "A pack with more than about 5,500 files") |
| Icon | a 512x512 baseline JPEG of at most 1 MB, the only kind `gmpublish` takes: a file that is no JPEG is an error, another size or kind a warning |
| Description | names the RTX package 3829070317 (an error otherwise) and the loader; says GMod itself cannot mount the item; names no game (an error); no straight double quotes (PowerShell 5.1 drops them when it passes the text as an argument); at most 8000 bytes |

```powershell
python -I scripts\check_pack.py $B --nlctl $nlctl --deep --hashes-json "$env:USERPROFILE\.rpai\work\<key>\hashes.json"
python -I scripts\check_pack.py --addon "$B\mmdhl_<n>" --mod "$B\pbr_<n>"     # before the archive exists
python -I scripts\check_pack.py $B --deep --keep-name <id8>                   # an update that keeps a published name
```

## Options

| Option | Meaning |
|---|---|
| `build` | a build folder (`out\packages\<n>`): one `mmdhl_*` folder (or one with `data_static\mmdhl`), one folder with `mod.usda`, one `.gma`, `icon.jpg`, `description.txt` |
| `--addon`, `--mod`, `--gma`, `--icon`, `--description` | a part given explicitly (wins over the found one) |
| `--hashes-json FILE` | rpai's `work\<key>\hashes.json` of a packed model (repeatable) |
| `--nlctl FILE` | `nlctl.exe`; default: `out\build\win64-release` (or `win64-debug`) `\loader\cli\nlctl.exe` in a folder above the archive. That can be an old build: give the current one ([pitfalls.md](../references/pitfalls.md), 39) |
| `--deep` | unpack every Model Hotloader packet and compare its SHA-256 (Windows) |
| `--toolkit DIR` | the RTX Remix Toolkit's folder, which holds `kit\python\python.exe` and `extscache\omni.usd.libs-*` (Pixar's USD for that Python); default: `%ProgramFiles%\NVIDIA Corporation\RTX Remix` when it holds both, else the layers are read by check_pack's own reader only (an info line says so). A folder without them exits 2 |
| `--no-usd` | do not start the Toolkit's Python: the layers are read by check_pack's own reader only |
| `--keep-name ASSET` | a model (8 to 64 hex digits of its asset id, as the `model <id8>` lines print it) whose published display name the user keeps: its non-ASCII, placeholder or tagged name is a warning, not an error (repeatable). Only for an item whose name the user explicitly kept. Players who installed the model keep its library name anyway; new installs get the kept name |
| `--keep-title` | the Model Hotloader package title and the archive title are the user's own choice: a game or other tag in them is a warning, not an error. Only when the user named the title in words: a pack of one game's characters called after the game, which Model Hotloader's library shows as the package's folder (2026-11-20). Pair it with `mmdhl_pack.py --keep-title` |

An add-on folder without `data_static\mmdhl` (a map remaster's Lua) is checked as a plain add-on: no
Hotloader checks and no `mmdhl_`/`pbr_` naming rule.

## Output and exit codes

`ok`, `WARN` and `ERROR` lines grouped by area, then `<e> errors, <w> warnings`. Exit 0 with no errors
(warnings allowed: read them, several must go into the report to the user); 1 with errors; 2 bad
command line. Standard library only; runs with `python -I` (it puts its own folder on `sys.path` for
`model_names.py`). The Toolkit's Python runs with `-I -B` and only opens layers, so the check still writes
nothing.

Tests: [test_names.py](test_names.py.md) (the name checks);
[test_mmdhl_pack_props.py](../../../tools/tests/test_mmdhl_pack_props.py.md) (static props, a readme naming a local
path), [test_check_pack_usda.py](../../../tools/tests/test_check_pack_usda.py.md) and
[test_texture_archives.py](../../../tools/tests/test_texture_archives.py.md) (the mod check) and
[test_check_pack_layouts.py](../../../tools/tests/test_check_pack_layouts.py.md) (the archive check in both package
layouts); `tools\test.ps1` runs those in `tools\tests`. The layer reader and the Toolkit's USD agreed on all 719 text
layers of 133 mods (2026-12-08). Written by Claude for this user; not third-party code.
