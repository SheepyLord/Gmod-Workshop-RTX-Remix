# The Model Hotloader Workshop package, on disk

What a pack's `mmdhl_<n>` add-on folder holds, how Model Hotloader reads it, and what that means for names and
settings. The code is in the repository's `packages\model-hotloader`: `mmd_hotloader\lua\mmdhl\` (`workshop.lua` installs,
`workshop_updates.lua` follows a model through updates, `workshop_export.lua` is the export dialog, `names.lua`,
`terms.lua`, `bodygroups.lua`, `first_person.lua`) and `source\mmdhl\native\` (`packages.cpp`, the exporter;
`sharing.cpp`, the packet codec). The release and build that ship are in `bin\mmdhl-native-release.json`.

## Layout

```
mmdhl_<n>\                                 deployed by the loader to garrysmod\addons\mmdhl_<n>\
  addon.json                               title, type, tags (and "ignore"); not read by Model Hotloader
  data_static\mmdhl\packages\<id>.json     the package manifest; <id> = 32 lowercase hex digits
  data_static\mmdhl\files\<sha256>.dat     one MMDPACK2 packet per distinct cache file
```

Every member is on GMod's add-on whitelist (`data_static/*.json`, `data_static/*.dat`), so `package_content.py`'s gmad
filter keeps them all.

**How it is found.** `W.Scan` runs one second after `InitPostEntity` and two seconds after `GameContentChanged`, and
lists `data_static/mmdhl/packages/*.json` in the `GAME` search path, which holds every mounted add-on folder. The loader
deploys the folder before GMod starts, so the scan finds it in the first map. GMod does not mount the Workshop archive
itself, whose files lie under `native/root/...` ([pitfalls.md](pitfalls.md), 16).

## The package manifest (`packages\<id>.json`)

UTF-8 JSON, at most **4 MiB** (`MaxPackageBytes`; larger is refused on install and by the exporter). The order of the
keys does not matter.

| Key | Rule on install (`W.ValidatePackage`) | Exporter / packer |
|---|---|---|
| `format` | `"mmdhl-package"` | |
| `version` | `1` | |
| `id` | equals the file name, 32 hex | random per export, so each build has a new one |
| `title` | clipped to 128 bytes; empty shows the id's first 8 digits | required, at most 128 bytes, no control characters |
| `author` | clipped to 128 bytes | at most 128 |
| `description` | clipped to 8000 bytes, multi-line | at most 8000; tab, CR, LF allowed |
| `created` | integer 0..2^40, else 0 | Unix time |
| `install` | `"workshop"` or `"user"` | `"workshop"`: a Workshop model (labelled, removed when the package goes). `"user"`: a demo pack, adopted as the player's own. **Our packs: always `"workshop"`** (the user, 2026-11-21; pitfall 37) |
| `folder` | clipped to 80 bytes; used for `user` installs only | omitted for `workshop`; our packs never carry it |
| `generator` | not checked | `{"release": "<release>", "build": "<build>"}` of the natives |
| `items` | 1..1000 entries (below) | |
| `files` | `{<cache path>: {size, sha256, packed}}` (below) | |

### `files` entries

| Field | Rule |
|---|---|
| key | a cache path: `assets/<64 hex>/manifest.json` (at most 64 MiB), `assets/<64 hex>/model.bin` (1 GiB), `textures/<64 hex>.png` (1 GiB), `static/assets/<64 hex>.gmdl` (props, 2 GiB); any other path refuses the whole package |
| `size` | integer 0..4294967295, the raw file size |
| `sha256` | 64 lowercase hex digits of the raw file |
| `packed` | integer 80..4294967295, the `.dat` file's size, at most `size + 80 + 8 * ceil(size / 1 MiB)` |
| expansion | `size` at most `max(1 MiB, packed * 256)`: a better-compressing file must be stored raw |
| total | all `size` together at most 16 GiB |

### `items` entries (characters)

| Field | Meaning and rules |
|---|---|
| `kind` | `"character"` |
| `asset` | the 64-hex asset id, the SHA-256 identity Model Hotloader gave the import; `rpai` keys end in its first 8 digits |
| `key` | optional: a stable identifier of the character within this pack (`mmdhl_pack.py --model-key ASSET=KEY`). Reuse it in every later build. Without it an update goes by the item's `source` or `terms.file`, if that is unique in the pack |
| `name` | the display name, clipped to 100 bytes; empty falls back to the id's first 12 digits. See "Display names" |
| `files` | the cache paths of this model, each in `files`. A character must list its `manifest.json` and `model.bin` and otherwise only `textures/<sha256>.png` whose name matches its hash. These are the raw import: generated archives (`materials-v5.gma`, carrier models) are never shipped; every game rebuilds them |
| `settings.spawn` | `{"scaleMultiplier": n}`, clamped to 0.1-4 on install |
| `settings.bodygroups` | `{"presets": {<name>: {"visible": [bool per PMX material]}}, "default": <name>}`. On install: at most 64 presets, names cleaned and clipped to 64 bytes, `visible` indices 1-512; `default` must be a **string** naming a preset, else it is dropped and the model spawns with its authored look. Presets named `1`, `2` arrive as a JSON array: pitfall 9 |
| `terms` | the terms-of-use record: `file` (the PMX name), `embedded` (`name`, `nameEnglish`, `comment`, `commentEnglish`, `copyright` from the PMX), `readmes` (readme files matched to the model: `name`, `text` at most 32 KiB, `folder`, `matched`, `truncated`, `encoding`); at most 240 KiB in all (`T.ForPackage`) |
| `fit` | the physics fit (`fit_overrides\<asset>.json`), without `editor.savedBy` / `savedByName`, at most 512 KiB; used only when `version` is 3 and `generator` 14, 15 or 18 (`W.ItemFit`) |
| `arms` | first-person arm parts, `{"<material slot>": -1, 0 or 1}` (`CleanArmsParts`: slots 0-4095, at most 1024) |

### `items` entries (static props)

A model that is not a character (a weapon, a held object, a case) is a **static prop** of Model Hotloader's props
library, and a package carries it as a `static` item. The export dialog lists props after the characters;
`mmdhl_pack.py --prop ASSET=NAME` packs one.

| Field | Meaning and rules |
|---|---|
| `kind` | `"static"` |
| `asset` | the 64-hex id: the SHA-256 of the prop's bundle |
| `name` | the display name in the props library, clipped to 100 bytes |
| `files` | exactly one path, `static/assets/<asset>.gmdl`, whose `sha256` equals `asset` (else the whole package is refused); at most 2 GiB. The bundle (header `GMLHOT1`) holds the mesh, its collision hulls and its textures as PNG |
| `settings.spawn` | `{"scale": n}`, the props library's spawn scale, clamped to 0.05-20 on install; absent for a prop never rescaled (a fresh import writes no library entry) |
| `terms` | the terms record, as for a character (`T.ForPackage('static', id)`) |

On install the settings go to `static/library/<asset>.json` and the terms to `terms/<asset>.json`, by the same rules as
a character's (below).

Prop textures load through GMod's PNG materials (`props/render.lua`: `Material('<hash>.png', 'smooth mips
noclamp')`), not through the `mmd/t/` VTF derivatives characters use, and ToPBR's imported game PBR converts
characters only (`cl_rtx_topbr_conversion.lua` walks `mmdhl.assets`): a prop has no automatic game PBR, and
the Remix hash of a prop texture has not been checked against a live one.

## The packets (`files\<sha256>.dat`, MMDPACK2)

The lossless block format of Model Hotloader's multiplayer model transfer (`packSharedBytes`):

```
offset 0   8 bytes   "MMDPACK2"
offset 8   u64 LE    raw size
offset 16  64 bytes  the raw file's SHA-256, lowercase hex ASCII
offset 80  blocks, until the raw size is reached:
           u32 LE    raw bytes in this block (1 .. 1 MiB; every block but the last is 1 MiB)
           u32 LE    stored bytes; high bit 0x80000000 set: stored raw (then equal to the raw count)
           ...       the stored bytes
```

Compressed blocks use Windows' Compression API with XPRESS Huffman (`COMPRESS_ALGORITHM_XPRESS_HUFF` = 4, buffer mode,
`cabinet.dll`). A block that does not shrink is stored raw; a file that would inflate more than 256 times its packet
(and is over 1 MiB) is packed with every block raw; Linux builds of Model Hotloader store every block raw (every
release reads both). The installer streams the packet to `BeginSharedFile` ... `CommitSharedFile`, which checks the
size, the bounds and the SHA-256. The same input packs to the same bytes. Two characters' packages of 85 and 37 MB raw
packed to 66 and 24 MB.

## Install, update, takeover, removal

**Install.** For each model that a mounted package provides (`W.Reconcile`, client):

1. A model that is not complete in the cache (a file missing or resized) is queued. Several install side by side: one
   file streams at a time, within a few milliseconds of each frame, up to three are written and verified, and one to
   four models (one per six logical threads) are checked (ADR 0255).
2. The check loads the assembled model off the main thread as using it would (`StartAssetCheck`). Only if it passes is
   the model recorded as installed.
3. `installed()` then writes, **each only if the file does not exist yet** (`writeIfMissing`):
   `library\<asset>.json` (`name`, `spawn`, `bodygroups`), `arms\<asset>.json`, `fit_overrides\<asset>.json`, and the
   terms record `terms\<asset>.json` (`SaveFromPackage`), all in `data\mmd_hotloader`.
4. The install is recorded in `data\mmd_hotloader\workshop\state.json` (`installed`, `name`, `package`, file times;
   `installing` while it runs, so an interrupted install resumes).

So a later build never changes an installed model's **name, presets, default, spawn size, arm parts, fit or terms**
(pitfall 7).

**Update** ([ADR 0278](../../../docs/decisions/0278-workshop-character-updates-follow-the-pack-model.md)). A model with
the same asset id is compared by the SHA-256 of its manifest and `model.bin`, so a revision of the same size installs
too. A character whose asset id changed replaces the earlier one of the same pack (its item and add-on folder) that has
the same `key`, else the same unique source: the library's folder, favourite and personal rename and the NPC and
player-model selections move with it, and an older carrier that a save needs stays available through that save. A model
that is already in memory shows its earlier mesh until the game starts again.

**Takeover** (the user: "even if user had imported it. Overwriting is okay"). A model in the player's cache without an
install record is the player's own import. A `workshop` package that provides it takes it over: only files whose hash
differs are written, then the package's `library`, `arms` and `fit_overrides` files go **over** the player's
(`writeOver`), each player file kept once under `data\mmd_hotloader\workshop\own\<asset>\`. The label shows the
package. When the package goes, the player's files come back and the model stays theirs (`restoreOwn`). A demo (`user`)
pack leaves such a model alone.

**Removal.** A model installed from a package that is no longer mounted (unsubscribed, switched off, or a requires-Remix
add-on hidden in a start without RTX) is deleted from the cache at the next scan, unless it is in use on the map, was
adopted (`user` install) or was taken over from the player's own import. Deleting a Workshop model in the library hides
it (Deleted Workshop models) and Restore installs it again.

**Origin.** Model Hotloader traces a package to the mounted Workshop archive that holds it. A folder the loader deployed
is none, so the origin falls back to the package title without a Workshop id, and the library's Workshop page button is
missing for such models (inferred from `workshop.lua`, not seen in a game).

## Display names (`names.lua`)

`N.EntryName` shows a library entry's name. For a Workshop model (and any model whose name is the model's own) it goes
through `N.Display`:

1. Nothing is changed unless translation is allowed for the model (`mmdhl_translate_names` on, and the model's recorded
   choice, or the player has seen the notice).
2. **An English reader** (the add-on's or the game's language is English) whose model name has non-ASCII characters, and
   whose terms record holds an ASCII `nameEnglish` that differs from it, sees `nameEnglish`: whatever the PMX's author
   wrote there, a rating tag or the PMX editor's default name included.
3. An ASCII name is shown as written to English readers.
4. Otherwise the name is queued for a machine translation and shown translated once the answer is cached
   (`data\mmd_hotloader\translations`), with the original beside it.

So give the item a plain ASCII name, the character's own name and nothing else (SKILL.md, "Names"). The terms record
keeps the PMX's own names; that is right, do not edit it.

## The exporter (`StartPackageExport`) and the two routes

The library's **Export as Workshop package** dialog (`workshop_export.lua`, `mmdhl_export`) collects per model the name,
`settings`, `terms`, `arms` and `fit`, asks the player to confirm each model's terms of use
(`mmdhl.terms.BeforeExport`), and calls the native `StartPackageExport`, which checks texts and limits, packs the files
and writes `garrysmod\data\mmd_hotloader\exports\<file name>.gma` (the title reduced to safe ASCII, at most 80
characters) plus, when a character preview is open, a 512x512 `.jpg`.

- **`hotloader_export.py`** (mmd-remix-pbr) runs the same collection and the same native call through rpai's game
  bridge, skips the terms dialog (hidden items only), waits for the archive and extracts it into the add-on folder;
  `gmapack extract` rebuilds `addon.json` from the archive's header.
- **`mmdhl_pack.py`** (this skill) builds the same folder offline from the cache files, with the names given on its
  command line.

Either way the folder name is the pack's (`mmdhl_<n>`), not the exporter's file name, and the package is in Workshop
mode with no `folder` (the user, 2026-11-21): the dialog's **Install as the player's own models (demo pack)** stays
unticked, and `check_pack.py` reports any other mode as an error (pitfall 37).

## Importing without the game

The game imports through a separate worker process, which also runs on its own, so a cache for `mmdhl_pack.py` can be
made with no game running (2-9 s per character, 0.1-0.3 s per prop):

```powershell
# a copy of the game's garrysmod\lua\bin: mmdhl_worker.exe, mmdhl_runtime_win64.dll, lib_coacd.dll
Set-Location <bin copy>
.\mmdhl_worker.exe --request <job folder>\request.json <cache folder>
```

- `request.json` is `{"source": "<absolute model path>", "options": {...}}`: options `{}` for a character, or
  `{"kind": "static", "axis": "auto", "collision": "hull", "scale": 1, "rotation": [0, 0, 0]}` for a static prop
  with the props library's defaults.
- The worker writes the cache files (a character's `assets/<id>/`, its `textures/<sha256>.png` and VTF
  derivatives; a prop's `static/assets/<id>.gmdl`) and its result to `status.json` in the job folder. Ids depend
  on the content alone: a game gives the same model the same id. It also lists the source in
  `%LOCALAPPDATA%\ModelHotloader\sources`, as every import does.
- The game's Lua writes the rest, so the caller must: a character's `library/<id>.json` (`name`, `spawn`) and each
  model's `terms/<id>.json`, the record `terms.lua` keeps (the PMX's embedded names and comment, and at most 8
  readmes). `mmdhl_pack.py` reads both.
- **Keep your own notes away from the model.** The readme search reads the folder above the model too, so a model
  folder inside the pack's working folder takes the pack's `README.md` as the model's readme. On 2026-11-20 a
  character and two props got the build notes this way, local paths and all, and terms go to every player.
  `check_pack.py` refuses a readme that names a drive path.
- Only readmes with a readme-like name (`matched`) reach a package: one named `使用规则.txt` stays out, and the
  model's terms are then its PMX comment.

## Eye whites travel only as material names

- The RTX package's steady eye whites pick an imported character's surfaces by the material's native name (眼白,
  白目, sclera, "eye white" and the like: `companion/nativeloader/lua/nativeloader/eye_white_names.lua`). A PMX's English
  name never reaches them, and a player's own picks stay in that player's
  `data/nativeloader/eye_white_choices.json`, which no package carries.
- To ship them, name the eye-white material in the pack's copy of the PMX: `sclera`, `眼白`, `<prefix>_Sclera01_A`.
- They light a whole material. Many game rips draw the white of the eye inside the face material, and marking that
  one lights the whole face (the user rejected it, 2026-11-25). Split the white out first, as hand-made ports do:
  the face mesh's small, light, unsaturated connected pieces beside the pupils, in mirrored pairs. Move those
  triangles into a new material right after the face, a byte copy of its entry with the new name and index count, and
  shift the material morphs' indices past it by one. Vertices, weights, bones and physics stay as they are; leave the
  pupil and the face unmarked.
