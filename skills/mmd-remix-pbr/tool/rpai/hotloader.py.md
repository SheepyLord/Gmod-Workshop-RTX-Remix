# hotloader.py

Read Model Hotloader's cache to learn how a PMX appears inside the game.

Model Hotloader imports a PMX into ``garrysmod/data/mmd_hotloader/assets/<id>/``:
a manifest, the PMX copy and a GMA with one VMT per PMX material
(``materials/mmd/<id16>/<name>_<index+1>.vmt``) and one uncompressed VTF per
unique base texture (``materials/mmd/t/<sha16>.vtf``). Remix hashes the GPU
texture, so every PMX material sharing a texture file shares one Remix hash.

Model Hotloader 2.3.1 keeps a source over 4096 at full size and names its VTF
``materials/mmd/tf/<sha16>.vtf`` instead: this module reads both folders (``_TEXTURE_FOLDERS``), so
such sheets get hashes too.

`find_asset_id` finds a PMX's import by the source path Model Hotloader recorded, else by the PMX's own bytes (each
manifest's `sourceHash`), the newest of several. `import_sources` reads that list where Model Hotloader keeps it since
2026-11-16, `%LOCALAPPDATA%\ModelHotloader\sources\<install>\characters.json` (`<install>`: the first 16 hex digits
of the SHA-256 of the cache's path in lower case), else in the cache's `sources.local.json`, its place before. An
install without either is no error: until 2026-12-21 rpai knew only the old file, and every command without `--asset`
stopped with `FileNotFoundError` on a current game.

Part of the `mmd-remix-pbr` skill ([SKILL.md](../../SKILL.md)); the full method and every option are in [tool/README.md](../../tool/README.md).

Run with the rpai venv's Python (`%USERPROFILE%\.rpai\venv\Scripts\python.exe`).

## Side effects

Reads Model Hotloader's cache (`garrysmod\data\mmd_hotloader\assets`) and its list of import sources; writes nothing.

## Exit codes

None: a library module, imported by `rpai` (`tool/rpai/cli.py`), not run on its own.
