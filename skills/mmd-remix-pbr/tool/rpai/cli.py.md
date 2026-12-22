# cli.py

Command line for Remix PBR AI.

python -m rpai run "E:\path\model.pmx"      hashes -> generate -> publish
python -m rpai hashes|generate|publish|remove "model.pmx"
python -m rpai status | doctor

Part of the `mmd-remix-pbr` skill ([SKILL.md](../../SKILL.md)); the full method and every option are in [tool/README.md](../../tool/README.md).

Run with the rpai venv's Python (`%USERPROFILE%\.rpai\venv\Scripts\python.exe`).

`publish`/`run` accept `--emissive-adaptive-intensity R` (or the same top-level JSON field).
It is a ratio to the fixed USD intensity per scene luminance, default `25` (tuned in game,
[ADR 0069](../../../../docs/decisions/0069-tuned-adaptive-eye-emission.md)); `0` opts out.
Publish multiplies the existing normalisation scale and `--emissive-intensity` by `R`, and writes
that input only for emissive maps whose cached class coverage contains `sclera`, `eye` or
`highlight`. Every hash for that sheet receives it. Other emitters and entries with no class
coverage stay fixed. The final adaptive USD value must fit 0..65504. This reuses existing maps;
there is no AI or texture regeneration. See [standards](../../references/standards.md) for the
exposure-1 derivation and the in-game tuning. PMX/hash dependencies load when constructing the model context;
option parsing and offline publish tests need only the standard library.
Class-key presence is authoritative: cached coverage is rounded to four decimals, so a tiny eye
region whose recorded fraction is zero still receives the input.

`generate` passes a sheet's per-texture `rough_map` / `metal_map` (paths absolute or relative to the
texture's folder; a missing one logs a warning and keeps the class values) to `compose` as authored
maps, and folds their paths, sizes and times into the texture's signature, so changing one regenerates
that sheet (2026-11-03). A sheet without them keeps its old signature. A `pattern_map` (2026-12-01, a game's
fine print as a height for the class keys `pattern` and `pattern_rough`) is passed and signed the same way.

`generate` also reads a sheet's `normal_convention` (`DirectX` or `OpenGL`; another value logs a warning
and the convention is measured) and `ai_detail`, passes them to `compose`, and folds them into the
texture's signature as `flags` (2026-12-01). A model's `uv_morphs` setting is applied when the context is
made (`pmx.read_uv_morphs`, `pmx.with_uv_morphs`; the log names the morphs and the vertices they move) and
is part of every texture's signature. A region rule's `mask` image (2026-11-17, `uvmask.rule_mask`) joins
the signature with its size and time, so a redrawn mask regenerates the sheet. Each of these is left out
of the signature when unused, so a sheet without them keeps its old signature.

`publish` reads a sheet's per-texture `alpha` setting (2026-12-07; by the source file's name, else by its
key) and passes it with each of the sheet's material overrides to `usda.write_model_layer`, which writes it
as the material's own transparency in place of the game's draw state (`usda.alpha_inputs`). It is checked
before anything is written, so a bad setting stops the publish; on a sheet with subsurface scattering it is
logged as ignored, since scattering forces the material opaque. It is not part of the signature: changing it
needs only a new `publish`.

`hashes` decides the hash function as the runtime decides `rtx.useObsoleteHashOnTextureUpload`
(`remixhash.resolve_obsolete_hash_option`: `user.conf`, the Remix Config files, then the DXVK Config files
the native loader lists, the package's first; 2026-11-09, before which it read only `rtx.conf` and predicted
XXH3), prints it with the file and line that decided it, and records both in `hashes.json` (`obsolete_hash`,
`obsolete_hash_source`). It predicts one hash per texture, one per function when the option cannot be told
offline. Earlier live hashes are reused only from a record with the same `obsolete_hash`, so the records
written from 2026-10-29 to 2026-11-08 (`false`) are not reused once; the predictions now equal those hashes.

The model key is `config.model_key`: a slug of the PMX's English name (else its name) without the
naming rule's tags, and the asset id's first 8 digits. It is an internal identifier (work folder, preset
file, layer file name), never a display name. A model whose key before 2026-11-17
(`config.legacy_model_key`) kept a tag is moved over on first use: its work folder is renamed to the new
key (when no folder of that name exists yet), a preset still named after the old key is read (with a
note to rename it), `publish` deletes the old key's layer and its DDS folder after writing the new layer,
`remove` deletes both keys' layers, and `compare` hides either.

## Side effects

The `rpai` command. Work files go to `RPAI_HOME\work\<model key>` (an old key's folder is renamed to it); `publish` writes the game's `rtx-remix\mods\ai_pbr` (layers, DDS, an atomically rewritten `mod.usda`) and prunes DDS files no layer references unless `--no-prune`; `hashes`, `compare` and `generate` talk to the running game through `gamebridge.py`. It never writes `rtx.conf`, `user.conf` or `!advanced_material_editor`.

## Exit codes

0 on success; 1 when a step fails (the reason is printed), a settings file or preset with an unknown name included
(`config.check_settings`: every command stops before it reads or writes anything else); 2 for a bad command line
(argparse).
