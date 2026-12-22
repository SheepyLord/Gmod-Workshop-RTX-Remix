# pbr_mod.py

Stages the **Remix mod folder** of a Workshop pack (`pbr_<n>`) from rpai's live mod (`ai_pbr`):
the named model layer(s), exactly the files they reference, and a `mod.usda` that lists only those
layers. The folder is the `--mod` input of `tools\package_content.py`, which deploys it to
`rtx-remix\mods\pbr_<n>`.

It does the same job as mmd-remix-pbr's `stage_pbr_mod.py`, which the procedure names first, without rpai's Python. Both
copy only what the layers reference and check every copy by SHA-256.

```powershell
$M = '<field install>\rtx-remix\mods\ai_pbr'
python -I scripts\pbr_mod.py $M <key> "$B\pbr_<n>" "<Name>" --dry-run   # what it would copy
python -I scripts\pbr_mod.py $M <key> "$B\pbr_<n>" "<Name>"
# two characters in one mod:
python -I scripts\pbr_mod.py $M <key 1> "$B\pbr_<n1>_<n2>" "<Name 1> and <Name 2>" --layer <key 2>
```

## Arguments

| Argument | Meaning |
|---|---|
| `src` | rpai's live mod, `<game root>\rtx-remix\mods\ai_pbr`. Read only |
| `key` | the rpai model key, the layer `models\<key>.usda` (`rpai status` lists them). rpai derives it from the PMX's English name without the naming rule's tags (`<name>_<id8>`); it stays a file name inside the mod and is never shown as a name |
| `out` | the mod folder to write; name it `pbr_<n>`, lowercase ASCII, the character's name only (a tag in it is refused; another form gets a warning). Must not exist |
| `label` | the character's name for the `mod.usda` doc string: `"<label> RTX PBR, packaged for the Workshop."`. A tag in it is refused |
| `--layer KEY` | another layer in the same mod (repeatable) |
| `--dry-run` | list the layers, texture counts and sizes; write nothing |
| `--replace` | replace an earlier staged mod at `out` (a folder holding only `mod.usda`, `models`, `textures`) |
| `--allow-game-install` | allow `out` inside a game install. Only when the user asked for that |

## What it does

First the names: `label` and the `out` folder's name go through [model_names.py](model_names.py.md)
(the user's rule of 2026-11-08: the character's own name only). A game, version, author, rating or
pack tag in either ends the run with exit 1 before anything is read or written, a dry run included.

For each layer it collects every `@...@` asset path:

- a path starting with `../` is a file of the mod (the layer's DDS maps): it must stay inside the mod,
  be Remix data (`.usd .usda .usdc .usdz .dds .png .jpg .jpeg .tga .bmp .exr .hdr .mdl .json .txt`, what
  a content package may deploy) and an ASCII path (what the loader deploys);
- any other path must be a Remix shader (`.mdl`, such as `AperturePBR_Opacity.mdl`) and is skipped.

It copies the layer and those files with their times (`copy2`), compares each copy's SHA-256 with its
source, writes `mod.usda` (the header rpai uses: `lightspeed_layer_type = "replacement"`, `metersPerUnit = 0.01`,
`upAxis = "Z"`) and moves the folder into place (built as `<out>.partial-<pid>`).

Output: `<n> textures (<MB> MB), <m> materials` (one line per layer, prefixed with its key when there
are several, and a total).

## Side effects

Writes only `out`. Refuses an `out` inside `src` (or the reverse), or inside a game install unless
`--allow-game-install`. Standard library only; runs with `python -I` (it puts its own folder on
`sys.path` for `model_names.py`).

## Exit codes

0 staged (or dry run done); 1 refused or failed (the reason on stderr, nothing left behind);
2 bad command line.

Tests: [test_names.py](test_names.py.md) (the name refusal). A published pack's mod was rebuilt byte for byte with it.
Written by Claude for this user; not third-party code.
