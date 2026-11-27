# Texture hashes, mod layers and what the runtime accepts

## The hash

Remix replaces a material by the hash of the game texture a draw binds. In this user's setup that hash is
XXH64 of the largest mip the game uploads (the VTF's top mip, unless the file clamps its size: below), because
`rtx.useObsoleteHashOnTextureUpload = True`. The RTX package sets it in its `classic_remix_defaults.conf` layer;
the runtime's own default is False, a different scheme. A mod built for one scheme does nothing under the other:
the user's two old blood mods never applied for that reason (found by reading the hashes back in game,
2026-10-27).

What gets hashed:

- **DXT1/3/5:** the top mip's blocks exactly as stored in the VTF (they are uploaded unchanged). Nearly every
  map texture is DXT, so prediction is exact.
- **BGRA8888:** the stored bytes (the tag textures).
- **Animated textures:** every frame is its own texture and hash (the animated water normal gave 29 hashes on
  gm_poolrooms).
- **LOD-clamped VTFs:** a VTF 7.3 or later can carry an LOD control resource (tag `LOD`) that limits the size the
  game loads at the usual texture detail (`mat_picmip 0`). The game uploads the clamped mip and Remix hashes that,
  not the file's top mip: Half-Life 2's AR2 ammunition crate is 512 px in the file and 256 drawn. To read it: the
  resource count is the `uint32` at byte 68 of the header, the entries follow from byte 80, 8 bytes each (a 3-byte
  tag, a flags byte, a `uint32` value); for `LOD` the value's low byte is the U clamp and the next byte the V clamp,
  each the log2 of a size. The mips left out are `max(log2 width - U, log2 height - V, 0)`. Hash that mip of every
  frame and keep the top mip's hash beside it (for a higher texture detail, which may lift the clamp; not
  measured). No remaster had a zero clamp; read one as no limit, not as a 1 px texture. Scanned on 2026-11-26: 21 of the seven remasters' 2,567 textures were clamped
  below their file's size, and every live hash read for one of them (20 textures) was the clamped mip's.
- **Opaque 24-bit uploads (X8R8G8B8):** the old runtime hashed a pad byte holding leftover memory, so the
  same sheet could hash differently between sessions. Runtime builds from 2026-10-26 20:20 on hash with the
  pad bits zeroed (deterministic); this repository's packaged runtime includes that change. Map textures
  are rarely affected; characters were.

## Predicted hashes

`tex_jobs.py` reads each VTF's top mip (the smaller mips are stored first, then frames, faces and depth
slices) and hashes it, for every frame. For an LOD-clamped VTF it adds the clamped mip's hashes (`lod_skip`), first
in Half-Life 2 PBR RTX's `tex_jobs.py`; the map pipelines copied before it, Modern House's to gm_boreas's, lack it
and got those hashes only from live reads: port it into a copy that lacks it. Results:

- modern_house: 106 of 110 predictions matched the live game exactly (2026-10-27);
- Backrooms: predictions verified in game for the DXT formats (5 of 5 checked);
- gm_poolrooms: offline hashes matched the live ones for every surface handled.

A prediction is wrong when the game uploads another copy of the texture than the one you hashed: a texture
path that the base game or another mounted addon also provides. On modern_house HL2's `lights/white`,
`lights/white002`, `lights/white003` and two de_elysion metals (`models/de_elysion/metal/metal_01`, `_03`)
hashed differently in game.

## Live hashes

- **gmRTX's Lua API:** `RemixMaterial.GetAllTextureHashes(<material name>)` returns the hashes Remix
  computed for the textures the game uploaded for that material. It knows only textures already drawn:
  load the map and look around (all regions) first. `live_hashes.py` runs it for every inventoried
  material and writes `work/live_hashes.json`; `tex_jobs.py` then adds the live hashes that are not another
  texture's prediction.
- **The debug module** (`gmcl_rtxdebug_win64.dll`, addon `rtx_debug`): `Remix.TrackedTextures` gives
  `{material, texture, hash}`; it needs single player, `-insecure` and `sv_cheats 1`.
- **gmRTX's categorisation:** `MaterialPipeline.AutoCategorisation.ExportHashes(file)` writes the decal list.
  gmRTX's smart-mark puts every world texture in `rtx.decalTextures` (3,862 hashes on gm_poolrooms); a
  `-0x...` entry in such a list means "removed".

Category bits (`RemixMaterial.SetHashCategory(hash, flags)` adds to what the hash has; `RemoveHashCategory`
clears all; `GetHashCategory` reads): 1<<2 sky, 1<<3 ignore, 1<<9 hidden, 1<<10 particle, 1<<12 decal
(DecalStatic), 1<<18 animated water. To toggle one for a test, read the flags, change them, and restore
with `RemoveHashCategory` then `SetHashCategory(original)`: a "restore" with `SetHashCategory` alone left the
pool floor hidden in the user's game (2026-10-26).

## When a hash does not match, or changes

| Cause | Example | What to do |
| --- | --- | --- |
| Another mounted copy of the texture path | modern_house's `lights/white*`, de_elysion metals | live hashes, merged by `tex_jobs.py` |
| The VTF's LOD clamp: the game uploads a smaller mip than the file's top one | Half-Life 2's AR2 ammunition crate (512 px in the file, 256 drawn) and Magnusson device; gm_stelliferous's `models/props_lights/light_panel_glass_backstage1` (1024, drawn at 512), never read live | hash the clamped mip too (`tex_jobs.py`'s `lod_skip`); a live read confirms it |
| gmRTX's solid-colour fix (`rtx_fixsolidcolor_enabled 1`) gave the material its own texture | gm_brmovie_complete's mirrors (16 px grey), a blue wall, car paint and chrome, frosted glass: 42 textures; one hash per material, cubemap copies each their own | live hashes from every material (draw the map whole, move the player through it), merged by `tex_jobs.py`; recompose to refresh `composed.json` |
| A different hash scheme | the old blood mods | check `rtx.useObsoleteHashOnTextureUpload` where the mod will run |
| The draw binds another slot than you tagged | the Water shader hashes `$normalmap`, not `$basetexture` | tag the slot the shader binds; read the live hash back |
| A tag texture created after the game mounted content | Modern House's mirror tag resolved to `vgui/white` | bind it at runtime with `SetTexture`; it also works after a restart |
| The texture changed | a map update, a replaced VTF reloaded | extract again, rerun `tex_jobs.py` and `build_mod.py` |
| Opaque 24-bit re-uploads (old runtime) | rpai's characters; Source re-uploaded textures about 13 times on gm_poolrooms | fixed in the 1.6.1-merge builds; re-check hashes after any runtime change |

## Checking that the replacements apply

- Report the counts: textures, predicted, matched live, live-only, left without a replacement and why.
- List the replaced textures that no live read confirmed (none of their hashes among their materials' live hashes,
  usually because no live read reached the material) and draw them, or check them by eye, before calling coverage
  done: each is still a guess. gm_stelliferous's one LOD-clamped light panel was such a guess, keyed on a hash the
  game never uploads (found 2026-11-26).
- Flip the mod in the running game from the same camera: `stock.py on`/`off` (it also takes the addon out)
  or, in a local single-player game behind the debug module's developer gate (started with `-insecure`, with
  `sv_cheats 1`; the repository's ADR 0237), the debug module's
  `RTXDebug.Remix.SetConfig("rtx.enableReplacementMaterials", "False", "True")` and
  `RTXDebug.Remix.RestoreConfig("rtx.enableReplacementMaterials")`. `RemixConfig.SetConfigVariable` refuses the
  replacement switches since the review of 2026-11-16 (the fixes' option allowlist: any server's Lua reaches it).
- Roughness overrides that are hard to see in shading show in Remix debug view 89 (primary perceptual
  roughness): behind the debug module's developer gate (a local single-player game started with `-insecure`, with
  `sv_cheats 1`), `Remix.SetDebugView(89, 0)`, undone with `Remix.RestoreConfig("rtx.debugView.debugViewIdx")`
  (used for character hair, 2026-10-26). `RemixConfig` refuses debug views to every Lua since the review of
  2026-11-16; the debug module 0.2.2 writes them through the Remix API behind that gate only (ADR 0237), and
  without it `SetDebugView` returns nil and a message naming the gate. `RTXDebug.Remix.Overrides()` gives each
  override's route (`remix_api` or `remixconfig`). Views used on lestnicha3: 23 albedo after the texture-stage
  ops (tints included), 32 raw albedo, 18 vertex colour, 22 material type, 89 roughness, 277 geometry hash, 812 height.
  `RTXDebug.SessionConfig(key)` returns only what the module itself set (nil otherwise), not a live value.

## Tints, detail passes and texture categories

gmRTX's smart-mark sorts every texture into Remix categories when a map loads (about 5 s after it, then
again for textures still pending). It puts every world texture and every BSP static-prop material into
DECAL_STATIC (0x1000). Remix applies the fixed-function texture factor (`D3DRS_TEXTUREFACTOR`, which
carries a material's `$color`/`$color2` on gmRTX's paths) only to decal, particle and allowBakedLighting
textures, so on those textures a tint multiplies the replacement albedo live. Consequences, verified on
lestnicha3 (2026-11-08):

- Don't bake tints into a replacement albedo of a DECAL_STATIC texture: the tint would apply twice.
- A tint above 1 (an edging's `$color2` 1.59) overflows to near black. Take that texture out of
  DECAL_STATIC from the addon (`RemixMaterial` category remove, then set, after smart-mark; recheck on a
  timer) and bake the tint instead.
- A material's `$detail` texture is drawn as a separate pass, which gmRTX marks decal plus ignore (0x1008):
  Remix never sees the grain. Bake it into the base.
- Hide a texture (fake light shafts) with the IGNORE category (1 << 3) from the addon rather than an empty
  replacement.
- A surface still unchanged after a correct hash: another mod that sorts earlier replaces the same hash
  (below).

## The mod folder

```
rtx-remix/mods/<map>_rtx/
  mod.usda          root layer; rewritten atomically on every build
  materials.usda    the replacements
  textures/         <texture with / as __>_<kind>_<sha1 of the PNG, 10 hex>[p].<a|n|r|m|h|e|t>.rtex.dds
```

### `mod.usda`

A USD 1.0 layer whose metadata carries `customLayerData` with `lightspeed_game_name` "Garry's Mod (x64)",
`lightspeed_layer_type` "replacement", `lightspeed_mod_name` and `lightspeed_mod_version`, plus
`metersPerUnit = 0.01`, `upAxis = "Z"`, `timeCodesPerSecond = 24`, and `subLayers` listing `./materials.usda`
(after `./lights.usda` or `./meshes.usda` when they exist; an earlier sublayer is stronger). The runtime
watches this file's timestamp.

### `materials.usda`

A hierarchy of `over` prims: `RootNode` → `Looks` → one `mat_<HASH>` per texture hash (16 upper-case hex
digits, no `0x`) → `Shader`. Schematically:

```
over "RootNode" { over "Looks" { over "mat_0123456789ABCDEF" { over "Shader" {
    <source asset: AperturePBR_Opacity or AperturePBR_Translucent>
    <one input per map and constant>
} } } }
```

| `Shader` attribute | Type | Notes |
| --- | --- | --- |
| `info:mdl:sourceAsset` | uniform asset | `@AperturePBR_Opacity.mdl@` or `@AperturePBR_Translucent.mdl@`, the runtime's built-in MDLs |
| `info:mdl:sourceAsset:subIdentifier` | uniform token | the same name without `.mdl` |
| `inputs:preload_textures` | bool | 0 to stream (Modern House and Backrooms, GBs), 1 to preload (poolrooms, 150 MB; lestnicha3, 0.6 GB, where streaming left the walkway floor at a tiny mip seen from a distance). Since runtime patch 0030 (ADR 0103, `rtx.texturemanager.preloadOnFirstDraw`, default True) a preload loads whole in the first frame that draws the material, not when the mod loads: a map's preloaded materials load in its first frames, all at once. Keep GB-size map mods streaming |
| `inputs:diffuse_texture` | asset, `colorSpace = "auto"` | the albedo DDS as `@./textures/<file>@`; `@@` authors it empty, which a constant diffuse needs |
| `inputs:normalmap_texture` | asset, `raw` | octahedral BC5; `int inputs:encoding = 0` |
| `inputs:reflectionroughness_texture`, `inputs:metallic_texture` | asset, `raw` | BC4 |
| `inputs:height_texture` | asset, `raw` | BC4 with max-filtered mips; `float inputs:displace_in` (depth over one texture repeat), `displace_out` |
| `inputs:emissive_mask_texture` | asset, `auto` | BC7; with `bool inputs:enable_emission`, `float inputs:emissive_intensity` |
| `inputs:transmittance_texture` | asset, `auto` | translucent materials |
| `inputs:subsurface_transmittance_texture` | asset, `auto` | thin-opaque foliage (lestnicha3): with `float inputs:subsurface_measurement_distance` > 0 and no diffusion profile, `subsurface_single_scattering_albedo`, `subsurface_volumetric_anisotropy`; `rtx.subsurface.enableThinOpaque` is True by default |
| constants | bool, int, float, color3f | `reflection_roughness_constant`, `metallic_constant`, `diffuse_color_constant`, `emissive_color_constant`, `ior_constant`, `thin_walled`, `thin_wall_thickness`, `transmittance_color`, `transmittance_measurement_distance`, `use_diffuse_layer`, `sprite_sheet_rows`, `sprite_sheet_cols`, `sprite_sheet_fps`, `use_legacy_alpha_state`, `blend_enabled`, `blend_type` |

### Textures

| Kind | Suffix | NVTT format | Colour space |
| --- | --- | --- | --- |
| albedo | `.a` | BC7, gamma-correct mips | auto (sRGB) |
| normal | `.n` | BC5 | raw |
| roughness, metallic | `.r`, `.m` | BC4 | raw |
| height | `.h` | BC4, max mip filter | raw |
| emissive, transmittance | `.e`, `.t` | BC7, gamma-correct mips | auto |

Content-named files are never overwritten while the runtime holds them open; the next build prunes unused
ones. Albedo keeps an alpha channel only for translucent or alpha-tested materials.

## What this runtime accepts in USD

The runtime is the RTX package's: the user's dxvk-remix-gmod fork on `c6b48ed1` with the remix-1.6.1 merge
plus this repository's patches (`runtime/base.json`, `runtime/patches`; in the user's game since
2026-10-25), deployed by the native loader under `native-loader\packages\rtx-remix-runtime\`. Its log line
`DXVK_Remix: remix-main+<hash>` names the commit of the patched tree that build came from (R19: `248fa6ee`
for the stored build, `b2129b8e` for GitHub's), so it changes with every runtime build.

- **Colour inputs load** (`color3f` constants for materials and lights). `rtx.usd.legacyIgnoreColors`
  (default False) brings back the old fork's behaviour of ignoring them. The older build `384581b1` (before
  2026-10-25) rejected every three-component input ("has unexpected type, using default value") and never
  loaded `alpha_test_type` or `blend_type` (`mmd-remix-pbr/references/runtime-notes.md` records both
  builds); rpai writes bools, floats and textures (and an opt-in `sss_radius` colour). The map pipelines write colours and need a
  runtime that loads them.
- **Colour constants are decoded as sRGB.** Pass sRGB values (the pipelines' `overrides.json` and
  `materials.json` are sRGB). Linear kelvin colours passed as constants rendered warmer than meant
  (gm_poolrooms' window and panel glow, 2026-10-26).
- **A bound emissive texture replaces the emissive colour constant:** bake the tint into the texture.
- **Unauthored inputs inherit from the game texture:** without `diffuse_texture = @@` the game's texture is
  used and `diffuse_color_constant` is ignored (mirrors, LED strips).
- **Translucent materials have no roughness.**
- **Normal maps are always decoded as octahedral;** `inputs:encoding` is written but ignored.
- **`alpha_test_type = 0` means "never": every texel transparent.** The default when it is left out is
  "always" (7). A rainbow-blood mod carried the 0 (2026-10-27).
- **Blending works:** `use_legacy_alpha_state 0`, `blend_enabled 1`, `blend_type 6` (emissive) makes an
  unordered emissive layer (gm_poolrooms' caustics).
- **Parallax:** `rtx.displacement.mode` 2 is on (0 off); about 1 ms at 4K on modern_house.
- `uint8` inputs load only when written as `uchar` (noted on the old build; unverified on this one).

## Mod priority and folder names

The runtime keeps its mods sorted by priority and then by folder path, and for a texture hash it returns the
first mod that replaces it (`AssetReplacer::getReplacementMaterial` iterating the mod set ordered by
`Mod::ComparePtrs`; read in the runtime source on 2026-10-31). Every folder mod has priority 0, except the
generated fallback mods named in `rtx.gmod.fallbackMods` (default `~gmod_topbr`), which runtime patch 0020
gives priority 1, after every authored mod whatever the names (ADR 0092). Among the others path order
decides, case-sensitive: `!` < digits < upper case < `_` < lower case < `~`.

| Folder | What | Order |
| --- | --- | --- |
| `!advanced_material_editor` | the user's AME profiles (never write there; its bridge resets it) | wins over every other mod |
| `!astra_startup_<map>` | the fork's startup GMA loader output | before every name without `!` |
| `Emissives` | HL2 fluorescent tube light, shipped in the RTX package | upper case: before lower case |
| `ai_pbr` | rpai's characters | |
| `base_mod` | the RTX fixes' base mod (37 MB) | before every `gm_...` and `modern_...` |
| `gm_br_rtx`, `gm_construct`, `gm_poolrooms_rtx` | map mods (`gm_construct` exists in the user's install; its content unverified) | |
| `modern_house_rtx`, `nl_blood_overhaul_rtx`, `pbr_<name>` (character packs), `rtx_water` | | |
| `~gmod_topbr` | the RTX fixes' generated materials: ToPBR's world conversion (opt-in, `rtx_topbr_enabled 0` by default) and the imported characters' game maps (DDS written at run time) | a fallback mod: loses to every authored mod (patch 0020); the fixes also skip hashes other mods already replace |

So a map mod beats ToPBR whatever its name, and loses to AME and to any earlier-sorting authored mod that
replaces the same hash: on modern_house five textures (grass, the pool ladder, two kitchen props, one light
texture) kept other mods' versions (2026-10-27). Name the folder `<map>_rtx` (the map's own name, no author
or version tag) and, before shipping, compare its hashes with every other folder in `rtx-remix/mods`
(collect the `mat_<HASH>` names of each `materials.usda`).

The runtime's `publishSearchPaths` comment says "the last mod wins": that is about resolving relative asset
paths, not about which material replaces a hash. Inside one mod, an earlier sublayer of `mod.usda` is
stronger (USD).

The two rules differ in a way that matters when mod folders are merged (read in the runtime source,
2026-11-12, `rtx_asset_replacer.cpp` and `rtx_mod_usd.cpp`):

- **Between folders, a hash is taken whole.** `getReplacementMaterial`, `getReplacementsForMesh` and
  `getReplacementsForLight` return the first folder's replacement; nothing of a later folder's override of
  that hash applies, even attributes the first folder left unset.
- **Inside one folder, sub-layers compose attribute by attribute**: a weaker sub-layer's attribute applies
  wherever the stronger one leaves it unset.
- **An empty override registers nothing.** A `mesh_` prim with no children, categories or particle system
  (`over "mesh_X" {}`) makes `processReplacement` return false, so the next folder's override of that hash
  is the live one.

So two folders become one only when no later folder sets something on a hash an earlier one owns. The
workshop-content-pack skill's `port_classic_mods.py` checks exactly that (the classic Poolday mods: the
mirror fix's `mat_3C0A7FF562C52317` override was dead, Poolday setting both its values; its
`mesh_345F539D9A62C372` category fix was live, Poolday's prim being empty).

## Hash replacements are global

A replacement applies wherever its texture is drawn: every map, every prop. Backrooms remastered 209
base-game textures (HL2 and CS:S `tile/`, `concrete/`, furniture) and Modern House 8; with `gm_br_rtx`
installed, those textures carry the Backrooms look on every map that uses them, and on modern_house too,
since `gm_br_rtx` sorts first. The sessions left it so; whether the user wants it is unverified: ask. To
keep a look on its map:

- **Tag textures.** The map's addon binds a texture of its own to the material at runtime (`SetTexture` on
  the slot the shader hashes), only on its map, and the mod targets the tag's hash. gm_poolrooms tags its
  water, light openings, hall panels and caustic classes; Modern House its mirrors.
- **Only the map's own textures.** Leave base-game textures (those found in VPKs, `src: vpk` in the
  inventory) to Remix or to a global mod.

## Reloads and discovery

- The runtime watches `mod.usda`'s timestamp. Write the DDS and `materials.usda` first, then replace
  `mod.usda` atomically (a temporary file and a rename). The swap takes about a second; with many
  preloaded textures it lagged about 9 s (rpai, on `384581b1`). Builds on `c6b48ed1` log no "swapped in"
  line, and `remix-dxvk.log` reaches the disk only when the game exits (RESEARCH.md, after R21): check in
  game.
- A new mod folder is found only at startup, or with Alt+X → Enhancements → Loaded USD Files → "Rescan Mods
  & Reload USD Stage".
- After a reload, texture streaming slows the next seconds (18 fps measured on Backrooms against a steady
  12.7 ms): wait before you measure. Each reload with many preloaded textures stalls the game briefly, so
  keep reloads few during captures.
- A production rebuild: Modern House's build puts the quality letter in the DDS name, so new files never
  replace open ones; gm_poolrooms' build skips names that exist, so delete its old DDS before switching.

## Remix options set from Lua

`RemixConfig.SetConfigVariable(key, value)` sets a live option (values as strings, vectors as
`"x, y, z"`). Since the review of 2026-11-16 it sets only the options the RTX package's own Lua sets (the sky,
weather, fog, tone curve and the other groups the fixes' `lua-guards` patch README lists, in
`packages/fixes/licenses/oversized-skinning/lua-guards/README.md`) and returns `false` for any other; a remaster that
needs one more asks for it to be added there. `RemixConfig.GetConfigVariable(key)` returns the value in `rtx.conf`, or `""`, never the live
value; so to put an option back, keep `rtx.conf`'s value or your own defaults table. Apply the options when
the map starts, again a few times in the first minute (the addons re-apply three times, 20 s apart) because
other code may reset them, and restore them at `ShutDown`. These are live changes only; the remaster writes
no config file. If the map owns the sky, answer the native loader companion's `NativeLoaderSkyOwner` hook
with the add-on's name (this repository's ADR 0031), and `NativeLoaderSkyFixed` with `true` for a sky that
belongs to the place, such as space (ADR 0248).

## Lights: Remix API lights, not USD

Map light entities reach Remix only as fixed-function lights of whatever models are drawn (view-dependent),
and world mesh hashes are unstable (the meshed world renderer `rtx_mwr_enable` is off), so lights anchored
to meshes in USD are fragile. All three remasters create Remix API lights from Lua
(`RemixLight.CreateSphere`, `CreateRect`, `CreateDisk`, `CreateCylinder`, `CreateDistant`, `DestroyLight`);
those lock the device and are safe from Lua. A distant light's radiance is what a white surface facing it
shows: the sun is about 4-5 (2200 blew the scene out). `build_mod.py` would sublayer a `lights.usda`; none
was written.

Remix API calls that create or destroy meshes and materials from Lua (`CreateMesh`, `DestroyMesh`,
`CreateMaterial`, `DestroyMaterial`) race GMod's render thread (`mat_queue_mode -2`) and crash in `d3d9.dll`;
`CreateMeshBatched` and persistent instances are safe (RTX Water, 2026-10-26). The remasters draw their own
geometry (mirrors, panels, curved tiles, caustic cells) as ordinary GMod meshes in
`PreDrawTranslucentRenderables` with tag textures; meshes drawn in `PostDrawOpaqueRenderables` never reach
Remix.

## How the mod reaches players

- **This repository (native loader):** a content package built by `tools/package_content.py` holds
  `native/root/rtx-remix/mods/<mod>/**` (kind `root-files`) and `native/root/garrysmod/addons/<addon>/**`
  (kind `lua-addon`), both `replace-owned` (ADR 0023). The loader deploys them at start-up from a Workshop
  item, a local archive or a development folder. A content package from a Workshop item needs no allowlist
  entry (loader 0.4.0 or later, ADR 0027), but since loader 0.14.0 only an item an account on that
  computer subscribed to deploys (Steam's `appworkshop_4000.acf` `subscribedby`; ADR 0111): an item a
  server or a script only downloaded does not. The folder name stays the mod's name, so the priority rules
  above apply unchanged. A deployed file that was changed is put back at the next start, the changed copy
  kept in `native-loader\backup\edits` (ADR 0035): do not hand-edit a deployed mod. Packing, checking and
  uploading: the workshop-content-pack skill.
- **The fork's startup GMA loader** (`docs/PBR_GMA_LOADER.md`): a startup `d3d9.dll` proxy reads
  `data_static/astra/<map>/rtx/startup.json` (version 1) from GMA addons, turns `.dds.dat` payloads into
  content-addressed `textures/<sha256>.dds` and `mod.usda.dat` into the layer, and publishes
  `rtx-remix/mods/!astra_startup_<map>/` after verifying every dependency. It accepts only the built-in
  `AperturePBR_Opacity.mdl`/`AperturePBR_Translucent.mdl` by name, and ships RTX IO off (it stalled texture
  uploads). None of the three remasters used it. The native loader removes that proxy (legacy migration); the
  two companions made for it (Cathedral of Mercury, the Korolevskiy Theater) were converted into content packs
  on 2026-11-09 with the workshop-content-pack skill's `astra_companion.py`. Their hash aliases, computed
  offline for the fork's renderer `384581b1`, still match the package's runtime: every material of both maps
  uploaded with a hash the mod replaces.
