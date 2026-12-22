# fit_map_mod.py

Splits a map remaster's Remix mod into Workshop-sized parts and fits each part under a byte budget, without re-encoding
a texture. For any other mod: [fit_mod.py](fit_mod.py.md).

A remix-map-pbr remaster's mod is `mod.usda`, `materials.usda` (one `over "mat_<HASH>"` block per texture hash, written
by the pipeline's `build_mod.py`) and `textures/*.dds`. The script:

1. **Splits by map.** Each block's texture is looked up by its hash (else by its `# <name> (<class>)` comment) in the
   pipeline's `work/textures.json`; its `materials` and `work/inventory.json` say which maps draw it. A block goes to
   the first `--part` whose maps use it, so the first part of a two-map remaster takes everything its map uses (shared
   textures included) and the second only what the other map alone uses. Blocks no part's maps use are left out; blocks
   with no map information go to the first part (both counted in the output).
2. **Shrinks without re-encoding.** Every DDS of these mods holds its full mip chain, and the encoder made each mip from
   the full-size image, so a texture at half size is the same file without its top mip: the header (width, height,
   top-level size, mip count) is rewritten and the rest copied byte for byte. A BC4/BC5 map whose top mip is one block
   repeated, holding one value per channel (a flat metallic, roughness, height or normal map), keeps only its tail from
   16 px down: it samples the same value everywhere, exactly as before. Byte-identical files are written once (checked
   by SHA-256) and the blocks point at the kept copy; constant maps of one value and size merge too.
3. **Fits each part under its budget**, tier by tier. A tier is applied to the least important textures first and stops
   as soon as the part fits; a later tier runs only when the earlier ones were not enough:

   | Tier | Cut | Least important first |
   |---|---|---|
   | `aux` | roughness, metallic and height maps at half the size of their albedo | models by instance count, then world textures by area share |
   | `props` | model (prop) textures at most twice their source VTF's size (albedo, normal, emissive; their aux maps follow) | instance count |
   | `world` | world textures above 2048 at 2048 | share of the world's brush area |
   | `prop-nrm` | model normal maps at half the size of their albedo | instance count |
   | `world-nrm` | world normal maps at half the size of their albedo | area share |
   | `halve` | every texture halved again, round by round, down to `--min-side` | as above |

   The order is a judgement of what shows least. A shared file takes the largest size any of its users still wants.
4. **Writes** each part as a mod folder named like the folder given (its name is the deployed name under
   `rtx-remix\mods`): `mod.usda` (the source's, with the part's `lightspeed_mod_name` and a `doc` saying where it came
   from), `materials.usda` (the part's blocks in source order, references rewritten to the kept copies) and `textures\`.
   Nothing else, so the folder is what `tools\package_content.py --mod` takes. Each part is written to
   `<folder>.partial-<pid>`, checked (re-parsed; every reference present, no unreferenced file, every DDS of the planned
   size and mip count) and only then moved into place.

```powershell
$W = '<the remaster''s fork worktree>'; $S = "$W\source\<remaster>\work"
python -I scripts\fit_map_mod.py --mod "$W\garrysmod\rtx-remix\mods\<remaster>" `
  --textures-json "$S\textures.json" --inventory-json "$S\inventory.json" `
  --part "$B\<part 1>\<remaster>_<map 1>=<map 1>" --part "$B\<part 2>\<remaster>_<map 2>=<map 2>" `
  --mod-name "<remaster>_<map 2>=<title>" --report "$B\fit-report.json" [--dry-run] [--force]
```

Name a part's folder `<remaster>_<map>`, never like the remaster's own mod: the deployed part would replace a full-size
build placed by hand.

## Options

| Option | Meaning |
|---|---|
| `--mod DIR` | the remaster's mod folder (`mod.usda` whose one sublayer is `./materials.usda`, `materials.usda`, `textures\`) |
| `--textures-json`, `--inventory-json` | the pipeline's `work\textures.json` (per texture: `w`, `h`, `world`, `share`, `instances`, `hashes`, `materials`) and `work\inventory.json` (`materials.<name>.maps`) |
| `--part FOLDER=MAP[,MAP]` | an output part and the maps it serves, in order (repeatable, at least one) |
| `--budget BYTES` | bytes of every file a part writes (default 3,850,000,000: room for a Lua add-on and the archive's index under 4 GB) |
| `--part-budget NAME=BYTES` | another budget for one part |
| `--mod-name NAME=TEXT` | the part's `lightspeed_mod_name` (default: the source's) |
| `--min-side N` | no non-constant map is cut below N pixels on its longer side (default 128) |
| `--report FILE` | JSON: per part its budget, the lossless and fitted sizes, each tier's textures cut and bytes saved, and every file with its source and output size, mip levels dropped, constant flag, merged duplicates and the materials using it |
| `--dry-run` | plan, print and report; write no part |
| `--force` | replace a part folder this script wrote before (one holding only `mod.usda`, `materials.usda` and `textures\*.dds`); any other folder is refused |

## Limits

Block-compressed 2D DDS only (BC1-BC7, DX10 or legacy FourCC headers); a file without a mip chain cannot be cut and
stays as it is. Constant detection covers BC4 and BC5 (the single-channel and normal maps; a BC7 albedo is never flat in
practice). A mod with other sublayers than `materials.usda` (`lights.usda`, `meshes.usda`) or an asset outside
`textures\` is refused. Byte sizes are exact: the budget check counts the files as they are written.

## Side effects and exit codes

Reads the mod and the two JSON files; writes only the part folders (and `--report`), never a game install. Standard
library only; runs with `python -I`. Exit 0 written (or planned with `--dry-run`), 1 refused or a budget out of reach
(nothing written for any part), 2 bad command line.

## Measured (2026-11-09, the Backrooms remaster)

14.25 GB for two maps came down to two parts of 3.84 GB in 13 s: `aux` for every texture, `props` for the models, `world`
for the 17 least-shown of 41 world textures above 2048 in the first part. In the game (16 cameras, wide and zoomed 3x) the
parts differed from the full mod by a median 0.94 and 0.81 of 255, two sessions of the full mod by 0.78 and 0.68; the
median fine detail kept was 99.3%, the lowest 92.6%. Cut files decode to the source's own mips pixel for pixel. Tests:
[test_fit_map_mod.py](test_fit_map_mod.py.md).

Written by Claude for this user. It reads the GPL fork's pipeline outputs (JSON) but holds none of its code.
