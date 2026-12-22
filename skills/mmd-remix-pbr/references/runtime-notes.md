# Runtime notes: Garry's Mod RTX with the native loader, Remix and Model Hotloader

State of 2026-12-22: the RTX package on Workshop item 3829070317, loader 1.1.0, Remix API 0.1000.4, Model Hotloader 2.3.1.
Older measurements carry their date. Installs: [docs/ENVIRONMENT.md](../../../docs/ENVIRONMENT.md).

## Paths

| What | Where |
| --- | --- |
| Game | `<field install>`, the user's game: `gmod_win64.exe` at its root on Garry's Mod's main branches, `bin\win64\gmod.exe` on the x86-64 beta. `<PoC install>` is the test copy of the public build. rpai stores the game it used last in `%USERPROFILE%\.rpai\config.json` (`game_root`). Never write in `GarrysMod_RTX_c` |
| Remix runtime | deployed from the RTX package: `native-loader\packages\gmod-rtx-remix\<version>_<generation>\runtime\d3d9.dll`. `bin\win64\d3d9.dll` is the player's own (DXVK, ReShade) and never written |
| Remix log | `rtx-remix\logs\remix-dxvk.log`: buffered, on disk only when the game exits. Never wait on it during a session: judge in the game |
| Mods | `rtx-remix\mods\`. rpai writes only the mod it is given (`ai_pbr`, or `--mod ai_pbr_2048`). Workshop packs deploy `pbr_<name>`; the RTX fixes write `~gmod_topbr` |
| Remix options | the package's layers, copied to `native-loader\remix\dxvk-<n>.conf` at each RTX start and listed before the player's `dxvk.conf`; the first file that holds an option wins. `rtx.conf` in the game's root outranks them all, `user.conf` outranks `rtx.conf`. `garrysmod\data\native-loader\status.json` (`activation.layers`) lists what the last start read. Never edit `user.conf`; ask before you edit the others |
| Console log | `garrysmod\console.log`, only with `-condebug`: read only your own session's part, never search the user's |
| Screenshots | `garrysmod\screenshots\` (the console's `jpeg`) |
| rpai | `%USERPROFILE%\.rpai`: `venv`, `models\pbrify`, `work\<model key>`, `sources\` (rebuilt PMX copies, converted game maps), `compiled_models.json`, `config.json` |
| Model Hotloader | the add-on `garrysmod\addons\mmd_hotloader` and its natives in `garrysmod\lua\bin`. Its data: `garrysmod\data\mmd_hotloader\` (`assets`, `textures`, `library`, `terms`). **Each import's source PMX path** lies outside the game: `%LOCALAPPDATA%\ModelHotloader\sources\<16 hex of the cache's path>\characters.json` (in the cache's `sources.local.json` before 2026-11-16) |

## Remix mod loading

- **Hot reload.** The runtime watches `mod.usda`'s timestamp; rpai rewrites it atomically at every publish, and the reload
  takes about a second. It logs no line the tools could wait for: `abtest.py` and `rpai compare` look for one for 30 s and
  then count on their settle times.
- **Auto-exposure** adapts for several seconds after a swap: after 8 s the first shot of a variant came out 8/255 darker
  than its repeat. `abtest.py`'s defaults (`--settle 20 --camera-settle 6`) hold the repeat noise at 1-2/255.
- **A new mod folder** is found at a start, or with Alt+X > Enhancements > Loaded USD Files > "Rescan Mods & Reload USD
  Stage".
- **Which mod wins a hash:** the first in path order, whole: `!advanced_material_editor` (the player's material editor:
  never write there), `ai_pbr`, `pbr_<name>`. `~gmod_topbr` ranks after every authored mod (`rtx.gmod.fallbackMods`,
  ADR 0092), and the fixes skip a hash another mod replaces.
- **Preloads.** rpai writes `preload_textures = 1` on every material (ADR 0102). Such a material loads whole in the first
  frame that draws it (ADR 0103): a character's first appearance is one long frame (0.11-0.32 s for 0.3-0.5 GB of maps),
  and characters nobody spawns cost nothing. Under real VRAM pressure undrawn ones drop to their smallest mips (ADR 0100).
  Every reload during a capture stages what is drawn again: keep them few.

## Texture hashes

- A material is keyed by the hash of the texture's top mip as uploaded: XXH64 under the RTX package, which `rpai hashes`
  works out and prints ([tool README](../tool/README.md#how-the-hashes-are-found)).
- **Live hashes count.** The game reports them through `RemixMaterial` in client Lua, only for textures it has drawn. Show
  hidden parts and run `rpai hashes` again: `scripts/reveal_hashes.py` does both and puts the visibility back.
- **Parts that are never drawn** keep predicted hashes: what a material morph hides (such as a `[Fullbody]` morph), and
  painted shadows, which need no PBR (below). Name them in the report.
- **After a restart and before packaging, run `rpai hashes` again.** An opaque sheet once came back under a new hash in a
  later session, before the runtime zeroed the unused byte of such uploads (2026-10-26). rpai keeps every hash the game
  ever reported for a texture, so nothing is lost by asking again. When a sheet loses its PBR, do this first.
- `RemixMaterial.GetAllTextureHashes` names a compiled model's shared texture on only one of its materials; rpai merges them.
- A re-import with changed textures changes the hashes: `rpai run` again.

## The RTX package's character features (they change what you see and measure)

In RTX sessions only, for Model Hotloader characters. Settings: RTX Remix tab, Rendering > Model outlines; the eye whites'
under Rendering > Eye whites.

- **Painted shadows are not drawn** (`nativeloader_hide_painted_shadows`, on; ADR 0104): overlays such as 目影 over the eyes
  and 发影 under the fringe, because path tracing casts the real shadow. Such parts get no live hash and need no PBR.
- **Solid hair** (`nativeloader_solid_hair`, on; ADR 0104): a hair part that is mostly opaque but cut by the alpha test loses
  the test. Hashes stay, so rpai's layers still apply.
- **Alpha:** Remix draws a character's texels at opacity 0.5 and above as solid (ADR 0081).
- **Steady eye whites**, with a manual chooser and a brightness slider that also scales rpai's eye emission:
  [standards.md](standards.md#the-companions-eye-whites-for-every-imported-character).
- **Characters load at their first use** (ADRs 0099, 0326): in a game a player hosts none is ready ahead. A first spawn
  takes 0.5-6 s: spawn and wait before `rpai hashes` or a capture.
- **Imported game PBR**, next.

## Imported game PBR (the RTX fixes' ToPBR)

Characters ripped from games bring the game's own maps beside the PMX, which does not name them. The RTX fixes convert them
by themselves (ADRs 0091, 0093, 0095, 0098):

- **What it reads**, by family beside the base texture `T_*_D`: Wuthering Waves `_N` (RG normal, alpha roughness, blue
  metalness; ADR 0131); Arknights: Endfield `_N`, `_P` (metallic, smoothness), `_E` (emission; ADR 0138); Silver Palace `_N`,
  `_MRA` (R metallic, G roughness), `_E`. Classes the game has no map for follow `aggressive.json`. Skin, face and eye texels
  stay protected, and faces get no material.
- **Pairing:** exact game names first; a renamed base pairs by its UV layout only with clear evidence, and otherwise
  abstains.
- **The source folder** comes from the import's recorded path (above). After one successful conversion the result is kept
  for that texture (`~gmod_topbr\textures\game_materials.registry`) and survives a deleted folder. An import without a
  recorded folder never converts. Maps added to the folder later are found when the model is imported again (ADR 0263).
- **Manual choices:** RTX Remix tab, Rendering > **Imported game PBR** (`rtx_topbr_game_editor` opens it as a window): List
  looked-at character, pick a material, then a family of maps, single maps with their game's layout, no game maps, or
  automatic. The page names the PBR Remix draws for each material. A choice applies to every character that shows the
  texture.
- **Switches:** `rtx_topbr_game_maps` (on); a notice at the top right counts materials while they convert.
- **Precedence:** an authored material always wins. An rpai layer on a sheet replaces ToPBR's whole material there, its game
  maps included.
- **Offline, for a pack.** A player's computer has no source folder, so a pack carries the converted maps. `GamePBR::Convert`
  compiles on its own (MSVC, C++17) from the fixes part's headers under `packages/fixes/licenses/oversized-skinning`, each
  from the newest layer that ships it (2026-11-19: autopbr's `dds_codec.h`, `dds_publish.h`, `pbr_policy.h` and
  `tests/game_pbr_types.h`, wuwa-maps' `game_pbr.h`, endfield-maps' `game_matching.inl`), with `vtf.cpp`'s
  `ConvertNormalMapToOctahedral`. Called as the fixes' worker calls it, it wrote the game's maps byte for byte. Each sheet's
  material is ToPBR's `WriteOpaqueMaterial` (with `bool inputs:enable_emission = 1` beside an emission map), keyed by the
  hash of its VTF. The headers are GPL-2.0: keep such a tool out of this repository.

## What this runtime does with a material

- **Colour inputs load** (`color3f`), and numbers in any integer type. The fork's build of before 2026-10-25 refused every
  colour; `rtx.usd.legacyIgnoreColors` (off) brings that back. rpai writes bools, floats and textures, which load on both,
  and one colour, the opt-in `sss_radius`.
- **Emission** is `emissive_mask_texture` (an sRGB colour, used as it is) times `emissive_intensity`, gated by
  `enable_emission`; with a texture, `emissive_color_constant` is ignored. Eye sheets carry `emissive_adaptive_intensity`
  too ([standards.md](standards.md#scene-adaptive-eye-emission-c-16-tuned-2026-10-31)).
- **Anisotropy cannot be given as a texture:** the runtime reads only a constant `anisotropy` (0 to 1), so rpai's `aniso` key
  does nothing.
- **Subsurface scattering** works under conditions and is not part of the standard
  ([tool README](../tool/README.md#subsurface-scattering-on-request)).
- **`rtx.eye.*`** applies to Source's eyeball draws, not to MMD eye meshes.
- **Huge textures:** over 96 MB Remix logs "doesn't fit into STAGING memory" and uploads them in one hitch. Harmless; cap a
  sheet with `max_size` when its detail does not need the size.

## rpai beside the game

**Run `rpai generate` at full speed, also while the user's game runs** (the user, 2026-12-07: "avoid limiting the speed"):
the default tile, no memory caps. A capped run took 17-19 minutes a sheet.

- One AI stage at a time: look for other `-m rpai` processes first. The venv's `python.exe` is a launcher; the interpreter is
  its child.
- **Never two publishes at once**, to one mod or from two sessions: both write the same `mod.usda.tmp`.
- Windows charges the VRAM that torch reserves to the commit limit. With a system-managed page file that limit grows on
  demand. If the game ever ends with an out-of-memory error during a run, tell the user; do not cap the next run unasked.

## Model Hotloader facts rpai uses

- rpai finds an import by the PMX's path, then by content (the manifest's `sourceHash`, the SHA-256 of the PMX).
  `--asset <id8>` binds a PMX to one import. `assets\<id>\model.bin` is the source PMX byte for byte.
- The model key is `<English name without tags>_<asset id's first 8 digits>`; the PMX editor's default English name gives
  `model_<id8>`. A compiled model's is `<name>_<sha1 of the model path>[:8]`. Work files lie in `%USERPROFILE%\.rpai\work\<key>`,
  the preset is `tool/presets/models/<key>.json`. rpai moves a work folder from an older, tagged key by itself.
- Part visibility, the camera and morphs: [testing-protocol.md](testing-protocol.md).
