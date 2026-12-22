# Texture hashes, mod layers and what the runtime accepts

## The hash

Remix replaces a material by the hash of the game texture a draw binds. Under the RTX package that is XXH64 (seed 0) of
the largest mip the game uploads: the package's `classic_remix_defaults.conf` layer sets
`rtx.useObsoleteHashOnTextureUpload = True`. The runtime's own default is False, a different scheme (XXH3), and a mod
built for one scheme does nothing under the other. workshop-content-pack's `rekey_mod_hashes.py --dry-run` says which
one a mod uses.

What gets hashed depends on the VTF's format (`tex_jobs.py`'s `top_mip`, each checked against live hashes):

| VTF format | Bytes hashed |
| --- | --- |
| DXT1, DXT3, DXT5 | the blocks as the file stores them; nearly every map texture |
| BGRA8888 with an alpha flag (`0x1000`, `0x2000`) | the stored bytes; the tag textures |
| BGRA8888 without one | the stored bytes with alpha set to 0 (uploaded as BGRX) |
| RGBA8888 | red and blue swapped |
| BGR888 | widened to BGRX with X = 0 |
| RGB888 | red and blue swapped, then widened to BGRX with X = 0 |

The runtime sets the unused byte of a 24-bit upload to 0 before it hashes it (builds since 2026-10-26; older ones hashed
leftover memory there).

- **Animated textures:** every frame is its own texture and hash.
- **LOD-clamped VTFs:** a VTF 7.3 or later can carry an LOD control resource (tag `LOD`) that limits the size the game
  loads at the usual Texture Detail. The game uploads the clamped mip and Remix hashes that, not the file's top mip:
  Half-Life 2's AR2 ammunition crate is 512 px in the file and 256 drawn. To read it: the resource count is the `uint32`
  at byte 68 of the header, the entries follow from byte 80, 8 bytes each (a 3-byte tag, a flags byte, a `uint32`
  value); for `LOD` the value's low byte is the U clamp and the next byte the V clamp, each the log2 of a size. The mips
  left out are `max(log2 width - U, log2 height - V, 0)`. Hash that mip of every frame and keep the top mip's hash
  beside it (a higher Texture Detail may lift the clamp; not measured). Read a zero clamp as no limit. Of the first
  seven remasters' 2,567 textures 21 were clamped, and every live hash read for one of them was the clamped mip's.
- **Texture Detail:** at Medium or Low (`mat_picmip` 1 or 2) the game leaves out that many top mips of every VTF without
  the flag `TEXTUREFLAGS_NOLOD` (`0x200`): the hashes change and every replacement keyed to them misses. RTX starts
  raise the setting to High for the session (ADR 0425). Tag textures carry the flag, so theirs hold at every setting
  (ADR 0426).

## Predicted hashes

`tex_jobs.py` reads each VTF's top mip (the smaller mips are stored first, then frames, faces and depth slices) and
hashes it for every frame, with the clamped mip's hashes beside them (`lod_skip`). modern_house matched 106 of 110
predictions (2026-10-27); most later misses were uncompressed formats, which gm_frutiger_aero's `tex_jobs.py` handles.

A prediction is also wrong when the game uploads another copy of the texture than the one you hashed: a path that the
base game or another mounted add-on provides too. On modern_house Half-Life 2's `lights/white`, `lights/white002`,
`lights/white003` and two `models/de_elysion/metal` textures hashed differently in game.

## Live hashes

- **The RTX fixes' Lua API:** `RemixMaterial.GetAllTextureHashes(<material name>)` returns the hashes Remix computed for
  the textures the game uploaded for that material. It knows only textures already drawn: visit every region first.
  `live_hashes.py` asks for every inventoried material and writes `work/live_hashes.json`; `tex_jobs.py` then adds the
  hashes that are not another texture's prediction. Where it answers nothing at all, sweep the map and take
  `RemixMaterial.DumpAllTextureHashes()` (GM). For a skybox's faces the answers came shifted by one face: use the
  predictions there (CC).
- **In the console:** `rtx_look_hash` (under the crosshair), `rtx_find_hash <hash>`, `rtx_find_texture_hash <name>`,
  `rtx_dump_all_hashes [part of a hash]`, `rtx_set_hash_category <hash> <flags>`.
- **The debug module** (`rtx_debug`): `RTXDebug.Remix.TrackedTextures` gives `{material, texture, hash}`.
- The RTX fixes' smart-mark puts every world texture into `rtx.decalTextures`; a `-0x...` entry in such a list takes a
  hash out.

Category bits (`RemixMaterial.SetHashCategory(hash, flags)` adds to what the hash has, `RemoveHashCategory` clears all,
`GetHashCategory` reads): `0x4` sky, `0x8` ignore, `0x200` hidden, `0x400` particle, `0x1000` static decal
(DECAL_STATIC), `0x40000` animated water. To toggle one for a test, read the flags, change them, and restore with
`RemoveHashCategory`, then `SetHashCategory(original)`: a "restore" with `SetHashCategory` alone left the pool floor
hidden in the user's game (2026-10-26).

## When a hash does not match, or changes

| Cause | Example | What to do |
| --- | --- | --- |
| Another mounted copy of the texture path | modern_house's `lights/white*` | live hashes, merged by `tex_jobs.py` |
| The LOD clamp | gm_stelliferous's `light_panel_glass_backstage1`, 1024 in the file, 512 drawn | `lod_skip` |
| An uncompressed format hashed as stored | gm_frutiger_aero's 66 RGBA8888 textures | the table above; `helpers/hash_why.py` sorts the misses by cause |
| The RTX fixes gave a one-colour texture's material a render target of its own (`rtx_solidcolor_<material>_rt`), or the package's placeholder stood in for a render target not drawn yet (`_nativeloader_inert_rt_v1`) | enamel, painted walls, mirrors, car paint | never key a replacement to that hash: it changes with the game's build and the RTX package. `gen_maptex.py` lists the materials and the add-on gives them their own texture back (`mapTextures`); take those hashes out of `live_hashes.json` |
| The player's Texture Detail below High | tags without NOLOD | the flag, for tags; the setting, for the rest |
| A different hash scheme | a mod made with Remix's default | `rekey_mod_hashes.py` |
| The draw binds another slot than you tagged | the Water shader hashes `$normalmap`, not `$basetexture` | tag the slot the shader binds; read the live hash back |
| A tag texture created after the game mounted its content | resolves to `vgui/white` | restart |
| The texture changed | a map update | extract again, `tex_jobs.py`, `build_mod.py` |

## Checking that the replacements apply

- Report the counts: textures, predicted, matched live, live only, left without a replacement and why.
- List the replaced textures that no live read confirmed and draw them, or check them by eye: each is still a guess.
- `rtx-remix\logs\remix-dxvk.log`, complete only when the game exits, has a line per mod's first load: `[RTX Mod Load]
  mod=<folder> ... materials=N ... textures=M`. Few or no materials where the mod has hundreds means USD dropped a
  layer: `check_pack.py --mod <mod folder>` names an `@` in a file name (lessons, CF).
- Flip the mod in the running game from the same camera: `stock.py on` and `off`.
- Debug views and the replacement switches need the debug module's developer gate (ADR 0237): a local single-player game
  started with `-insecure`, with `sv_cheats 1`. Then `RTXDebug.Remix.SetDebugView(89, 0)`, undone with
  `RTXDebug.Remix.RestoreConfig("rtx.debugView.debugViewIdx")`, and
  `RTXDebug.Remix.SetConfig("rtx.enableReplacementMaterials", "False", "True")`. Views used: 23 albedo after the
  texture-stage operations (tints included), 32 raw albedo, 18 vertex colour, 22 material type, 89 roughness, 277
  geometry hash, 812 height. `RemixConfig` refuses both to every Lua. `RTXDebug.Remix.SessionConfig(key)` returns only
  what the module itself set: nothing in Lua reads an option's live value.

## Tints, detail passes and texture categories

The RTX fixes' smart-mark sorts textures into Remix categories 3 s after a map loads (`rtx_auto_categorize_delay`), then
again for textures still pending. It puts every world texture and every static-prop material into DECAL_STATIC. Remix
applies the fixed-function texture factor (`D3DRS_TEXTUREFACTOR`, which carries a material's `$color` and `$color2`)
only to decal, particle and allowBakedLighting textures, so on those a tint multiplies the replacement albedo live
(lestnicha3, 2026-11-08):

- Don't bake a tint into the albedo of a DECAL_STATIC texture: it would apply twice.
- A tint above 1 (an edging's `$color2` 1.59) overflows to near black. Take that texture out of DECAL_STATIC from the
  add-on after the smart-mark, check again on a timer, and bake the tint instead.
- A material's `$detail` texture is drawn as a separate pass marked decal and ignore: Remix never sees the grain. Bake
  it into the base.
- Hide a texture (fake light shafts) with the ignore category from the add-on rather than an empty replacement.

## The mod folder

```
rtx-remix/mods/<map>_rtx/
  mod.usda          root layer; rewritten atomically on every build
  materials.usda    the replacements
  textures/         <texture with / as __>_<kind>_<sha1 of the PNG, 10 hex>.<a|n|r|m|h|e|t|s>.rtex.dds
```

Only folders directly under `rtx-remix\mods` that hold a `mod.usda` are mods.

### `mod.usda`

A USD 1.0 layer whose metadata carries `customLayerData` with `lightspeed_game_name` "Garry's Mod (x64)",
`lightspeed_layer_type` "replacement", `lightspeed_mod_name` and `lightspeed_mod_version`, plus `metersPerUnit = 0.01`,
`upAxis = "Z"`, `timeCodesPerSecond = 24`, and `subLayers` listing `./materials.usda` (after `./lights.usda` or
`./meshes.usda` when they exist; an earlier sublayer is stronger).

### `materials.usda`

A hierarchy of `over` prims: `RootNode`, in it `Looks`, in it one `mat_<HASH>` per texture hash (16 upper-case hex
digits, no `0x`), in each its `Shader`:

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
| `inputs:preload_textures` | bool | 1: every mip loads in the first frame that draws the material (`rtx.texturemanager.preloadOnFirstDraw`, ADR 0103) and stays, until video memory runs short and nothing has drawn it for 10 s. 0: streamed by what the screen shows, soft at grazing angles. Preload a mod up to about 1.4 GB, only the most-seen floors of a larger one |
| `inputs:diffuse_texture` | asset, `colorSpace = "auto"` | the albedo DDS as `@./textures/<file>@`; `@@` authors it empty, which a constant diffuse needs |
| `inputs:normalmap_texture` | asset, `raw` | octahedral BC5; `int inputs:encoding = 0` |
| `inputs:reflectionroughness_texture`, `inputs:metallic_texture` | asset, `raw` | BC4 |
| `inputs:height_texture` | asset, `raw` | BC4 with max-filtered mips; `float inputs:displace_in` (depth over one texture repeat), `displace_out` |
| `inputs:emissive_mask_texture` | asset, `auto` | BC7; with `bool inputs:enable_emission`, `float inputs:emissive_intensity` |
| `inputs:transmittance_texture` | asset, `auto` | translucent materials |
| `inputs:subsurface_transmittance_texture` | asset, `auto` | thin-opaque foliage: with `float inputs:subsurface_measurement_distance` above 0 and no diffusion profile, `subsurface_single_scattering_albedo`, `subsurface_volumetric_anisotropy` |
| constants | bool, int, float, color3f | `reflection_roughness_constant`, `metallic_constant`, `diffuse_color_constant`, `emissive_color_constant`, `emissive_color_tint`, `ior_constant`, `thin_walled`, `thin_wall_thickness`, `transmittance_color`, `transmittance_measurement_distance`, `use_diffuse_layer`, `sprite_sheet_rows`, `sprite_sheet_cols`, `sprite_sheet_fps`, `use_legacy_alpha_state`, `blend_enabled`, `blend_type` |

### Textures

| Kind | Suffix | NVTT format | Colour space |
| --- | --- | --- | --- |
| albedo | `.a` | BC7, gamma-correct mips | auto (sRGB) |
| normal | `.n` | BC5 | raw |
| roughness, metallic | `.r`, `.m` | BC4 | raw |
| height | `.h` | BC4, max mip filter | raw |
| emissive, transmittance | `.e`, `.t`, `.s` | BC7, gamma-correct mips | auto |

Content-named files are never overwritten while the runtime holds them open; the next build prunes unused ones. File
names hold only `A-Z a-z 0-9 _ . -`. Keep a texture at 8K or less: the staging buffer is 96 MB, and a 16384 px BC7
albedo stayed resident whole, about 1 GB (CF).

## What this runtime accepts in USD

The runtime is the RTX package's: the user's dxvk-remix fork at the commit in `runtime/base.json` with every patch of
`runtime/patches`, NVIDIA's `main` of 2026-12-17 among them. The loader deploys it with the package under
`native-loader\packages\gmod-rtx-remix\<version>\`.

- **Colour inputs load** (`color3f` constants for materials and lights). `rtx.usd.legacyIgnoreColors` (default False)
  brings back an older build's behaviour of ignoring them.
- **Numbers and switches take any integer type** and, for whole numbers, floats; an attribute of another type is left
  out with a warning in the log.
- **Paths stay on this computer:** a path to another computer's share or to a device is refused, in layers, textures and
  archives (ADR 0455). Relative paths, as the pipelines write them, are never affected.
- **Colour constants are decoded as sRGB.** Pass sRGB values. Linear kelvin colours passed as constants rendered warmer
  than meant (gm_poolrooms, 2026-10-26). `emissive_color_tint` is the exception: linear, up to 10.
- **A bound emissive texture replaces `emissive_color_constant`:** bake the tint into the texture or give
  `emissive_color_tint`.
- **Unauthored inputs inherit from the game's texture:** without `diffuse_texture = @@` the game's texture is used and
  `diffuse_color_constant` is ignored (mirrors, LED strips).
- **Translucent materials have no roughness.**
- **Normal maps are always decoded as octahedral;** `inputs:encoding` is written but ignored.
- **`alpha_test_type = 0` means "never": every texel transparent.** Left out, it is "always" (7).
- **Blending works:** `use_legacy_alpha_state 0`, `blend_enabled 1`, `blend_type 6` (emissive) makes an unordered
  emissive layer (soap bubbles, caustics).
- **Parallax** is on (`rtx.displacement.mode` 2): about 1 ms at 4K on modern_house.

## Mod priority and folder names

The runtime sorts its mods by priority, then by folder path, and for a texture hash returns the first mod that replaces
it (`AssetReplacer::getReplacementMaterial` over the set ordered by `Mod::ComparePtrs`). Every folder mod has priority 0
except the generated fallback mods named in `rtx.gmod.fallbackMods` (`~gmod_topbr`), which come after every authored mod
(ADR 0092). Among the others path order decides, case-sensitive: `!`, digits, upper case, `_`, lower case, `~`.

| Folder | What |
| --- | --- |
| `!advanced_material_editor` | the player's material editor profiles: they win over every other mod; never write there |
| `!hl2_pbr_rtx`, `!hl2_pbr_rtx_shipped_2k` | the weapons' and items' PBR, the second in the RTX package |
| `Emissives` | a Half-Life 2 tube light, in the RTX package |
| `ai_pbr` | rpai's characters on this machine |
| `base_mod` | the RTX fixes' base mod |
| `<map>_rtx`, `pbr_<name>`, `rtx_water` | map remasters, character packs, RTX Water |
| `~gmod_topbr` | the RTX fixes' generated materials (ToPBR, imported characters' game maps) |

So a map mod beats ToPBR whatever its name, and loses to an earlier-sorting authored mod that replaces the same hash.
Before shipping, compare its hashes with every other folder in `rtx-remix/mods` (the `mat_<HASH>` names of each
`materials.usda`).

Two rules differ when mod folders are merged:

- **Between folders, a hash is taken whole.** Nothing of a later folder's override of that hash applies, even attributes
  the first folder left unset.
- **Inside one folder, sub-layers compose attribute by attribute**: a weaker sub-layer's attribute applies wherever the
  stronger one leaves it unset.
- **An empty override registers nothing.** A `mesh_` prim with no children, categories or particle system (`over
  "mesh_X" {}`) leaves the hash to the next folder.

So two folders become one only when no later folder sets something on a hash an earlier one owns;
workshop-content-pack's `port_classic_mods.py` checks exactly that.

## Hash replacements are global

A replacement applies wherever its texture is drawn: every map, every prop. A remaster that replaces base-game textures
(Backrooms: 209 of Half-Life 2's and CS:S's) gives them its look on every map that uses them. To keep a look on its map:

- **Tag textures.** The map's add-on binds a texture of its own to the material at run time (`SetTexture` on the slot
  the shader hashes), only on its map, and the mod targets the tag's hash.
- **Only the map's own textures.** Leave base-game textures (`src: vpk` in the inventory) to Remix or to a global mod.

The user accepted the overlap between map packs and wants each pack to stand alone (2026-11-20).

## Reloads and discovery

- The runtime watches the USD files a mod is made of (`rtx.usd.reloadOnChanged`, `watchDependencies`). Write the DDS and
  `materials.usda` first, then replace `mod.usda` atomically (a temporary file and a rename). A reload with many
  preloaded textures stalls the game for seconds, and streaming slows what follows: wait before you measure.
- Restart the game before you judge a rebuilt mod: changed files under old names, or a layer that failed once, may not
  come back with a reload (lessons, FK, AH, CF).
- A new mod folder is found only at a start, or with Alt+X, Enhancements, Loaded USD Files, "Rescan Mods & Reload USD
  Stage".

## Remix options set from Lua

`RemixConfig.SetConfigVariable(key, value)` sets a live option (values as strings, vectors as `"x, y, z"`; text only as
one plain line in the option's own form, ADR 0454) and returns `false`, with "refused" in the console, for one outside
its list: the groups `rtx.atmosphere.*`, `rtx.weather.*`, `rtx.volumetrics.*`, `rtx.tonemap.*`, `rtx.autoExposure.*`,
`rtx.bloom.*`, `rtx.postfx.*`, `rtx.di.*`, `rtx.translucentMaterial.*`, `rtx.gmod.*`, and single ones such as
`rtx.skyMode`, `rtx.skyBrightness`, `rtx.ignoreGame*Lights`, `rtx.fallbackLightMode` and `rtx.pathMaxBounces`. The
replacement switches, `rtx.displacement.mode`, `rtx.skyReprojectScale` and `rtx.antiCulling.*` are not on it
(`packages/fixes/licenses/oversized-skinning/lua-guards/README.md`; a remaster that needs one more asks for it there).
It also returns `false` for an option this runtime does not have.

`RemixConfig.GetConfigVariable(key)` returns the value in the configuration files, or `""`, never the live value: keep
your own table of defaults to restore. Apply the options when the map starts, again a few times in the first minute, and
put them back at `ShutDown`.

## Lights: Remix API lights, not USD

The map's light entities reach Remix only as fixed-function lights of whatever models are drawn (view-dependent), and
world mesh hashes are unstable (the meshed world renderer `rtx_mwr_enable` is off), so lights anchored to meshes in USD
are fragile. Every remaster creates Remix API lights from Lua (`RemixLight.CreateSphere`, `CreateRect`, `CreateDisk`,
`CreateCylinder`, `CreateDistant`, `DestroyLight`). A distant light's radiance is what a white surface facing it shows:
the sun is about 4-6 (2200 blew the scene out).

Remix API calls from Lua that create or destroy meshes and materials (`RemixMesh.CreateMesh`, `DestroyMesh`,
`RemixMaterial.DestroyMaterial`) race the game's render thread and crash in `d3d9.dll`. The remasters draw their own
geometry (mirrors, panels, curved tiles, the 3D skybox) as ordinary GMod meshes in `PreDrawTranslucentRenderables` with
tag textures; meshes drawn in `PostDrawOpaqueRenderables` never reach Remix.

## How the mod reaches players

A content package built by `tools/package_content.py` holds the mod and the add-on (ADR 0023). The loader deploys it
at start-up from a Workshop item, a local archive or a development folder. A Workshop item needs no allowlist entry
(ADR 0027) but must be one an account on that computer subscribes to: an item a server or a script only downloaded
does not deploy (ADR 0111), and on a server that blocks client Lua only a subscribed item's Lua runs (ADR 0336). The
folder name stays the mod's name, so the priority rules above apply unchanged. A deployed file that was changed is put
back at the next start and the changed copy kept in `native-loader\backup\edits` (ADR 0035): do not hand-edit a
deployed mod.

A package's manifest names every file. Loaders before 1.1.0 read 1 MiB of it, about 5,700 files with `pack_mod.py`'s
short names (178-185 bytes each) and 4,400 with long ones, and skip a package with more; 1.1.0 reads 4 MiB (ADR 0339).
A mod of more textures than that keeps them in `.usdz` archives, which the runtime reads where they lie and every loader
deploys (ADR 0340, workshop-content-pack's `texture_archives.py`).

The fork's older start-up loader for GMA add-ons (`docs/PBR_GMA_LOADER.md`, folders named `!astra_startup_<map>`) does
not run beside the native loader; workshop-content-pack's `astra_companion.py` converts an add-on made for it.
