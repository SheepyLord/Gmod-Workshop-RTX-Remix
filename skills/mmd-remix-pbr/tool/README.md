# Remix PBR AI (rpai)

Makes and upscales PBR textures for **RTX Remix** from a character that has only diffuse textures, and publishes them as
a hot-reloadable Remix mod. Built for Garry's Mod RTX and models imported through **Model Hotloader** (PMX/PMD).

```
rpai run "<models>\<character>\<character>.pmx"
```

## What it does

| Step | Command | How |
| --- | --- | --- |
| 1. Find the Remix hashes | `hashes` | Asks the running game over its console (`RemixMaterial.GetAllTextureHashes` per material). Textures the game has not drawn yet (hidden outfit parts, overlays a morph shows) get hashes **predicted offline** from Model Hotloader's VTFs, or a compiled add-on's |
| 2. AI maps | `generate` | Takes the **original** images from the PMX folder, not the game's copies. Upscales them with PBRify (DAT) up to 4096 px, then makes normal, roughness and, if asked, height maps |
| 3. Tuning by material | `generate` | Sorts every PMX material into a class (cloth, metal, skin, face, iris, ...) by its name and sphere map, then **rasterises the classes into texture space** from the PMX's UVs: a shared atlas is metal in some texels and cloth in others |
| 4. Publish | `publish` | Encodes DDS with the Remix Toolkit's NVTT exporter and its own BC7/BC5/BC4 settings, writes `over "mat_<HASH>"` layers into `rtx-remix/mods/ai_pbr/`, and the runtime reloads them |

The AI models are [PBRify_Remix](https://github.com/Kim2091/PBRify_Remix) v1.7.2 (CC0), the ones NVIDIA's ComfyUI Remix
workflow chains.

## Install

```
powershell -ExecutionPolicy Bypass -File setup.ps1     # downloads: ask the user first
rpai doctor
```

`setup.ps1` puts the venv and the weights in `%USERPROFILE%\.rpai` (`RPAI_HOME` overrides). Keep that path short:
PyTorch's DLLs fail to load from long ones (WinError 206). The code folder can lie anywhere.

Needs Python 3.12, an NVIDIA GPU (torch 2.8 cu129; tested on an RTX 5090) and the RTX Remix Toolkit (it brings
`nvtt_export.exe`). For live hashes the game runs.

## Use

1. Import and spawn the model in the game, so that Remix draws its textures.
2. `rpai run "<model.pmx>"`.
3. **The first time only:** Remix finds a new mod folder at start-up, or with **Alt+X > Enhancements > Loaded USD Files >
   "Rescan Mods & Reload USD Stage"**. After that every publish reloads by itself within about a second: the runtime
   watches `mod.usda`'s timestamp.

| Command (each takes the PMX path) | Purpose |
| --- | --- |
| `run` | hashes, generate, publish |
| `hashes` | refresh the hashes (again after showing hidden parts) |
| `generate` | the maps, into `%USERPROFILE%\.rpai\work\<model key>\`; up-to-date textures are skipped, `--force` redoes them |
| `publish` | DDS and the mod's layer |
| `remove` | take this model out of the mod |
| `compare` | shoots the running game without and with this model's layer from the current camera, side by side in the work folder |
| `status`, `doctor` | the published models; the installation |

Options: `--only "衣.png,髪.png"`, `--max-size 2048`, `--upscaler span` (about 40x faster, a little softer), `--height
--displacement 0.03` (height maps for parallax, off by default), `--emissive-intensity 0.7` and
`--emissive-adaptive-intensity 25` (eye emission, both at publish), `--mod my_mod`, `--settings tune.json`, `--asset`,
`--mdl`, `--game-root`, `--no-live`, `--no-prune` (keeps the DDS an A/B's other layers use), `--tile 256` (smaller
inference tiles; by itself rpai halves the tile when CUDA runs out of memory).

For an audience with **8 GB cards** the cap belongs to `generate`:
[Publishing for 8 GB GPUs](../SKILL.md#publishing-for-8-gb-gpus).

Look at `work\<model key>\preview.jpg` (per texture: albedo, classes, normal, roughness, metallic, emissive) and
`classes.json` (class and reason per material) before you publish.

## Settings

### Where a setting comes from

Later wins: the built-in defaults (`rpai/classify.py`), each `--settings` file in order, the **per-model preset**
`presets/models/<model key>.json` (found by itself), the command line. A file can `include` others, which merge before it.

- `presets/aggressive.json` is the style most characters use: every material class pushed away from Remix's legacy
  roughness 0.7, skin and faces left alone.
- `presets/mild_normals.json` takes cloth and leather back to the subtler relief of before (0.9, 0.7).
- `presets/on_request/` holds tested looks nobody kept as a standard. Nothing loads them by itself.

The upscaled albedo and the raw AI maps are cached in `work\<model key>\raw`, so re-tuning recomposes in seconds, and only
the textures that hold a changed class.

**A name rpai does not know stops it**, with the file, the class, the key and the nearest known one. `doc` and keys that
start with `_` are notes.

```json
{
  "doc": "<character> (<pmx>, <source folder>), reviewed <date>: what each part is and why.",
  "include": ["../aggressive.json"],
  "presets": {"cloth": {"rough": 0.65, "rough_ai": 0.35}, "_materials": {"38": "metal"}},
  "textures": {"丝袜.png": {"max_size": "source"}},
  "regions": [{"texture": "衣.png", "within": ["cloth"], "class": "metal", "hue": [28, 58], "sat": [0.3, 1], "val": [0.5, 1]}]
}
```

`_materials` pins a PMX material (0-based index) to a class. `uv_morphs` is under "Outfits switched by UV morphs". The
command line's values can stand at the top level too (`"max_size"`, `"emissive_adaptive_intensity"`, ...).

### Tuning: a class's keys

| Key | Effect |
| --- | --- |
| `rough`, `rough_ai` | base roughness; how much of the AI map's local variation is kept around it |
| `metal` | metallic |
| `normal` | strength of the AI normals (0 flat, above 1 amplified), and of an authored normal map |
| `height` | strength of the AI height, with `--height` |
| `emissive` | light emitted, as a multiple of the albedo |
| `f0` | lifts the class's median luminance on the mesh to this reflectance (one factor a sheet, at most 3x) |
| `delight` | the share of broad painted shading taken out of the albedo |
| `original` | 1: leave these texels to Remix; a sheet of only such classes gets no material |
| `sss`, `sss_radius` | subsurface scattering, on request only (below) |
| `rough_level`, `rough_gain`, `rough_min`, `rough_max`, `rough_own`, `pattern`, `pattern_rough`, `normal_ai`, `grain`, `grain_scale`, `weave`, `weave_period`, `weave_rough` | over a game's own maps (below) |
| `aniso` | **nothing today.** rpai writes it as `anisotropy_texture`, and the runtime reads no such input: only a constant `anisotropy` (0 to 1; `rtx_material_data.h`, every build looked at up to 2026-12-22) |

### A texture's settings

`"textures": {"<file name>": {...}}`. Paths are absolute or relative to the texture's folder; `%USERPROFILE%` and a leading
`~` are expanded, so a preset names no user's folder.

| Setting | Effect |
| --- | --- |
| `max_size` | a number, or `"source"`: lifts or lowers the cap for one sheet, such as a fine mesh in small cells of a huge sheet |
| `presets` | class keys for this sheet alone |
| `albedo_source` | a recoloured copy as the albedo and the AI's input ("Recoloured albedo") |
| `normal_map`, `rough_map`, `metal_map` | maps used as made, instead of the AI's |
| `normal_convention` | `"DirectX"` or `"OpenGL"` for an authored normal map, when the measurement is wrong or abstains |
| `ai_detail` | true: keep the AI's normal and roughness beside authored maps |
| `pattern_map` | a game's fine print as a height |
| `alpha` | the material's own transparency ("Sheer parts drawn wrong") |

### Region rules (parts of a material)

Anime sheets paint gold trim and embroidery straight onto cloth, so a class per material cannot make them metal. A region
rule gives texels another class by the colour painted under them. Rules apply in order, each on the classes the rules
before it left: one can turn gold islands into metal and the next the white stones inside them into gem.

| Key | Meaning |
| --- | --- |
| `texture`, `class` | the sheet; the class its texels take (both needed) |
| `within` | only texels of these classes |
| `hue`, `sat`, `val` | an HSV range (hue may wrap) |
| `rect` | an area, in UV fractions x0 y0 x1 y1 |
| `islands` | 0.6: take each whole UV island (one connected piece of the unwrap) of which at least that share matches; with `rect`, texels outside it count as misses |
| `box` | with `islands`: only islands whose centre lies in this box (PMX units, Y up) |
| `mask` | a grey image in the sheet's UV space; only its white texels (above 127) count |
| `open` | false: skip the opening against speckle, which erases lines under 3 texels |

- Only texels that a UV triangle covers are matched. One opening removes speckle and one dilation keeps anti-aliased edges.
- **Judge colours on the raw sheet**, not on the tinted class preview: a tinted overview once made maroon panels look navy
  and led to a wrong "silver" rule.
- **One material that is many things** (game rips: dress, skin, gold and shoes on one sheet): texel colours overlap, since
  champagne gold and warm skin shading read alike, but each island is one thing. Set `islands` in a gap between the
  shares, never near an observed value: at 0.6 an island at 0.60 flipped between runs.
- **Paint that no colour range separates** needs a mask traced from the sheet. A missing mask file stops the run, since the
  rule would otherwise take every texel of its classes. A redrawn one regenerates the sheet.
- With a mask of whole islands and no colour range a rule makes a part wholly one material: a buckle is never half metal.
  A later rule within `metal` gives the stones set in it back to `gem`.

## How classes reach the texels

Remix replaces materials **per texture hash**, and MMD textures are shared atlases: one cloth sheet can serve 39
materials, eight of them metal fittings. No AI roughness map tells red cloth from red-painted metal, so level and metalness
come from the class, and the AI map gives only its *local variation*.

**UV island borders (gutters).** PBRify reads an island's edge against the empty sheet as a relief step: a ridge up to 78
degrees steep, in the game a thin crease where the front and back halves of a leg meet. Three things keep it out
(`compose.gutter_fill`):

- before the normal, roughness and height models run, a band of 1/128 of the sheet round the islands takes the nearest
  island's texel;
- the finished maps repeat the island edges in that band, so filtering and mips never blend gutter values in;
- a class's mean roughness counts only texels on the mesh.

Maps made before 2026-10-25 keep their creases until `generate` runs again.

## Faces and eyes

A cel-painted face keeps its drawing: flat normals, no AI roughness, matte skin, mouth and lashes, a mirror-smooth iris, a
little emission in the eye white, the iris and the catchlight. No style preset touches these classes. The values and their
evidence are in [standards.md](../references/standards.md).

Emission is the albedo's own colour times the class's weight. Class borders stay sharp in that map, and its gutters repeat
the island's edge, so mips never spread skin paint as a glowing rim. Fixed emission glows beside dimly lit skin and fades
in bright scenes, so on sheets with the classes `sclera`, `eye` or `highlight` rpai also writes
`emissive_adaptive_intensity`, which follows the scene's light. `--emissive-adaptive-intensity R` is its ratio to the fixed
fallback (default 25, tuned in the game; 0 opts out), `--emissive-intensity` scales both; both work at publish, without
regenerating ([derivation](../references/standards.md#scene-adaptive-eye-emission-c-16-tuned-2026-10-31)). For a pack that
is published already: [`set_adaptive_emission.py`](../scripts/set_adaptive_emission.py.md).

**A part that glows** (a spirit tail, a lamp) needs a class of its own on its sheet, since emission is a class key. On a
sheet of its own, give the class it has an `emissive` in that texture's `presets`; the shape stays in the alpha. On a
shared sheet, pin the part to a class nothing else there uses (`wet`), redefine that class for the sheet, and carve out
what must not glow with a region rule. The sheet's `emissive_intensity` is its strongest weight; the map carries colour
only.

## Body skin: left as Remix renders it

A sheet that is only skin gets no material. Skin on a shared sheet gets the legacy look: roughness 0.7, flat, original
colours. Tattoo and decal sheets classed as skin are left to Remix too. The full-body test behind this is in
[standards.md](../references/standards.md#why-body-skin-is-left-to-remix-full-body-aabb-2026-10-25).

**Changes to body skin are made and applied only when the user asks** (de-lighting, relief from the model's own normal map,
subsurface scattering, another roughness, also on shared sheets). A look that was tested and not kept goes to
`presets/on_request/`; `--settings presets/on_request/<file>.json` shows it again. `generate` prints a note whenever skin
gets PBR.

### Subsurface scattering, on request

`"sss"` (Remix's `subsurface_radius_scale`) and `"sss_radius"` (RGB, a `color3f`) turn on the diffusion profile for a sheet
whose every class asks for it. What to know (measured on the runtime of 2026-10-25, read again in the source on
2026-12-22):

- The scattering term **replaces** the diffuse light and comes from one probe ray per pixel; the indirect light has none.
  Where the probe misses, only the sheen is left: near-black skin.
- rpai forces the material opaque (`use_legacy_alpha_state 0`, `blend_enabled 0`), because the probe then hit opaque
  geometry only. Since NVIDIA's merge of 2026-12-17 it takes alpha-tested hits too; not measured again. Never on decal or
  overlay sheets, which need their alpha.
- The skin's colour comes from the transmittance, grey by default: rpai binds the albedo as
  `subsurface_transmittance_texture`.
- The mean free path is radius x scale x `rtx.subsurface.diffusionProfileScale` x 0.01 world units.
- It warmed the skin and let red bleed between the fingers, but darkened it by 3-8/255, softened its relief, drew streaks
  along the forearms and showed a band where the body meets a skin piece on another sheet. The user rejected it.

## Metals, and parts drawn wrong

- **Gold type per character:** painted gold reflects little (F0 0.17-0.55 against real gold's 0.74), so polished it mirrors
  a dim room as dark bronze. Painted golds get a satin metal (0.30-0.36); bright silver and tiny jewellery stay polished.
  `"f0": 0.74` brings satin gold back to the original's brightness, with a paler look as its price. Measure the metal's F0
  on the mesh first (standards.md, "Gold and metal type per character").
- **Look at what every metal material covers.** A pearl on a metal earring became a dark chrome ball, white rose petals
  named "jewelry" dark chrome roses.

### Sheer parts drawn wrong: a texture's `alpha` setting

Remix takes a material's transparency from the game's draw state. A sheet painted with soft alpha that the game draws
alpha-tested shows as a ragged, opaque patch: a chiffon panel at alpha 0.3-0.6 looked torn. `alpha` replaces the draw state
for that material:

```json
"textures": {"饰.png": {"alpha": {"blend": "alpha", "alpha_test": "always"}}}
```

`blend` is a blend type (`alpha`, `multiplicative`, ... or 0-10; false: none), `alpha_test` a test (`always`, `greater`, ...
or 0-7; default `always`), `alpha_test_reference` a threshold from 0 to 1. It is read at publish. It applies to every part
drawn with that texture: keep it to sheets whose alpha is meant to blend, and leave lace and cut-outs alone. Candidates
show by the share of half-clear texels on the islands each material covers (the chiffon 85 %, lace sleeves 3 %).

**A trim that comes out in patches.** Remix draws a character's texels at opacity 0.5 and above as solid (ADR 0081), so a
see-through trim painted with uneven alpha round 0.5 is solid in blotches. Give it one alpha under 0.5 in a copy of the
sheet (0.45 for a dense film; the two texels past the islands' edges too) and name the copy as `albedo_source`.

## Maps the model or the game ships

An artist's map beats a guess.

- **Found by name.** For a texture named `X_BaseColor` (also `_Albedo`, `_Diffuse`, `_Color`) the files `X_Normal`,
  `X_Roughness`, `X_Metallic` and `X_Height` beside it replace the AI's, without class tuning.
- **Named in the preset.** `normal_map`, `rough_map` and `metal_map` do the same under any name. The class's `normal`
  strength still scales the normal map: set the sheet's classes to `normal` 1.0 in its `presets` (the defaults are made for
  the weak AI normals). Skin stays flat at its 0. With a normal map and a roughness the AI stage is skipped, unless
  `ai_detail` is set.
- **Which way green points** is measured: against the height map when there is one, else by curl (a height field's slopes
  have none, and green read with the wrong sign gives them plenty). Below a margin of 1.5 OpenGL is assumed; that was wrong
  on two atlases of one game rip and turned the folds inside out: `normal_convention` settles it. The game rips measured
  so far were DirectX.
- **Blue may be no z.** Game rips keep the normal in red and green and a mask in blue: z is rebuilt.
- **A flattened map** (red and green alike) holds one slope channel. `compose.relief_normals` rebuilds the height along its
  diagonal, drops shapes broader than 96 texels and fades out over the last 12 texels of an island, since the front and
  back halves are rebuilt apart. Its slopes are subtle: strengths of 8-16.

### The game's own maps: `rough_map`, `metal_map`

The RTX package converts the maps of Wuthering Waves, Endfield and Silver Palace characters by itself
([runtime-notes.md](../references/runtime-notes.md#imported-game-pbr-the-rtx-fixes-topbr)): look there first. For more than
that:

- [`wuwa_maps.py`](../scripts/wuwa_maps.py.md) matches each PMX sheet, tile by tile, to the Wuthering Waves textures it was
  made from and writes normal, roughness and metalness at the sheet's size, with masks for region rules. A `_N` map given
  as `normal_map` directly lends only its red and green: its roughness (alpha) and metalness (blue) need these grey copies.
- [`ue_toon_maps.py`](../scripts/ue_toon_maps.py.md) makes roughness and metalness from an Unreal toon set (`_d`, `_m`,
  `_id`; Neverness to Everness), which has neither.

A toon game's roughness is right for its fabrics and coarse where a matcap stood in for gloss (gold at 0.2 and 0.5,
crystals at 0.45). `"rough_max"` caps the map for a class (fabrics at 0.85, so nothing turns chalky); `"rough_own"` (0-1)
blends the class's own `rough` over it: `{"metal": {"rough": 0.2, "rough_own": 1}}`.

### Contrast and patterns over a game's maps

A pack made from converted game maps alone read as one material: "the roughness is very weak and I can not distinguish"
(the user, 2026-12-01). A toon game keeps most of a sheet within a few hundredths of roughness, and its fine prints
outside the normal map. Over an authored roughness:

| Key | Where | Effect |
|---|---|---|
| `rough_level` | class | moves the class's median roughness on the mesh to this level |
| `rough_gain` | class | scales the roughness round that median (prints, seams, painted sheen); 1, 0 or absent: as authored |
| `rough_min` | class | a floor applied last, so a strong gain makes no mirror spots |
| `pattern_map` | texture | a grey image of a fine print's height, `128 + 32 * h` (h in units of the print's spread): 128 where there is none |
| `pattern` | class | the print raised as relief: its median slope where it is (0.18 is about 10 degrees) |
| `pattern_rough` | class | its raised parts that much smoother (0.1 moves roughness by up to 0.1 either way) |

Each class takes its own level: on one sheet a satin 0.3, armour 0.12, a cotton 0.65. With spare classes (`rubber`, `wet`,
`nail`) redefined for the sheet, it holds as many materials as the game has regions. No script here makes the pattern map
or the region masks: that pack took the pattern from the game's roughness (features under 7 texels: `2x - opening -
closing`, so region borders give nothing) and the masks from its region IDs (`_RGID`; on older exports the `_ID` map, whose
red marks skin). In the user's game it changed 8.9-20.8/255 against a repeat noise of 0.5-1.3.

### Fabric detail over a game's maps

A Wuthering Waves character's normals tilted 4-5 degrees at the median, so the clothes read as a doll's painted shell;
Endfield's and Girls' Frontline 2's have 11-23 degrees of fine relief (the tilt left after a 16-texel blur). These keys add
the surface:

| Key | Where | Effect |
|---|---|---|
| `ai_detail` | texture | keeps the AI's normal and roughness beside the authored maps |
| `normal_ai` | class | the AI's relief added over the authored normal |
| `rough_ai` | class | with `ai_detail`: the AI's variation round the class's mean, over the authored roughness |
| `grain`, `grain_scale` | class | an irregular textile grain, median slope; 48 gives slubs some 10 texels long |
| `weave`, `weave_period` | class | a plain weave, median slope; texels per thread |
| `weave_rough` | class | thread crests that much smoother than the valleys |

Slopes add up against a measured target. Sizes are texels of the sheet: a sheet upscaled twice needs twice the texels. A
woven surface laid over every fabric was "incorrect" to the user: give it to the fabrics that have one.

## Recoloured albedo

`"albedo_source": "<path>"` makes a recoloured copy of a sheet the albedo and the AI's input, and always publishes it,
since the game still holds the original. On request:

- [`recolour_skin.py`](../scripts/recolour_skin.py.md) moves a skin sheet's base tone to a reference's. Body skin: only when
  the user asks. Measure the base on the mesh (`--pmx`, `--materials`), or the sheet's background fill counts too.
- [`even_albedo.py`](../scripts/even_albedo.py.md) evens the colour blocks a sheet paints on separate islands, which meet in
  hard edges wherever hair twists. A plain red test albedo that removes the blocks shows they are the texture's, not the
  light's.

## Imports, copies and compiled models

- **Moved or renamed model folders** are no problem: a PMX is matched to its import by the path the import recorded, then
  by content (`sourceHash` in each import's manifest).
- **A re-import whose source folder is gone:** `--asset <id8>` binds a byte-identical PMX to it. With no copy anywhere,
  `garrysmod\data\mmd_hotloader\assets\<id>\model.bin` is the source PMX byte for byte, and the manifest names the textures
  it needs (`materials[].base`).
- **Sheets over 4096:** Model Hotloader keeps them at full size (`mmd/tf/` instead of `mmd/t/`). rpai reads both. Cap one
  with `max_size` when its detail does not need it; textures over 96 MB upload in one hitch, and Remix logs "doesn't fit
  into STAGING memory", which is harmless.

### Remaking a layer

The same PMX imported twice gives two model keys and one set of Remix hashes, and the key that sorts first wins every shared
hash. So a remake under a new key removes the old layer (`rpai remove "<pmx>" --asset <old id>`) and marks its preset
superseded; `rpai publish --asset <old id>` brings it back. Show the model's hidden parts first
([`reveal_hashes.py`](../scripts/reveal_hashes.py.md)): one old layer carried wrong predictions for every hidden part, so
those had never been replaced. Carry the decisions the user accepted for single sheets over.

### Outfits switched by UV morphs

Some models switch outfits by sliding UVs across an atlas. The per-model setting `"uv_morphs": ["[Morph2]"]` rasterises
those triangles at their morphed UVs too; without it the second outfit's half of the sheet is gutter fill. The game cannot
play such a switch: [`bake_morph.py`](../scripts/bake_morph.py.md) writes a copy of the PMX with the morph applied, imported
as its own character, and the layer made for the source covers it.

### Compiled models (`--mdl`)

A character can also reach the game as a compiled add-on: a QC compile of the PMX with VMT and VTF materials. Give the
model's path once; rpai remembers it for that PMX (`%USERPROFILE%\.rpai\compiled_models.json`):

```
rpai run "<character.pmx>" --mdl models/<author>/<game>/<name>.mdl
```

- The PMX still gives the UVs, names and images. Its materials are matched to the MDL's **by name**; each VMT names its
  `$basetexture`, and that VTF is what Remix hashes. Files are looked up in the MDL's own add-on, the other folder add-ons,
  then `garrysmod/`.
- The model key is `<name>_<sha1 of the model path>[:8]`. DXT blocks upload unchanged, so predicted hashes are exact.
- `abtest.py --asset models/.../x.mdl` frames the spawned entities of that model; it cannot hide parts.
- **The PMX's images must not carry an alpha the VMT would cut.** Many VMTs alpha-test at 0.5 even where the game's VTF is
  opaque, so a toon mask kept in alpha (Wuthering Waves `_D`) cuts the material away. Point the PMX at RGB copies, and
  look at a capture before you move on.
- **A second skin family** draws other VMTs with their own hashes: make a second PMX, its materials renamed like that skin's
  VMTs and pointed at its images, under its own model name, bound to the same `--mdl`.

## How the hashes are found

Remix hashes the top mip of each texture as uploaded: XXH64 under the RTX package (its classic defaults set
`rtx.useObsoleteHashOnTextureUpload = True`), XXH3 by Remix's own default. Model Hotloader's VTFs with an alpha flag go up
as BGRA; opaque ones as BGRX with the pad byte hashed as zero; a compiled add-on's DXT blocks unchanged. `hashes` prints
which function the game uses and the file and line that decided it ([remixhash.py.md](rpai/remixhash.py.md)).

- **Live hashes win**; a prediction only fills in a texture the game has not drawn. With this rule 251 of the 264 live
  hashes on record are reproduced, and the 13 misses are opaque sheets from before 2026-10-26, when the runtime still
  hashed leftover bytes. `hashes` lists what is predicted: show those parts and run it again.
- A hash the game reported once is kept ("live (earlier run)"), also for `--no-live` runs and parts hidden at the time.
- The console channel is the `WM_COPYDATA` message behind Source's `-hijack`; Lua runs through `lua_run_cl`, and the client
  answers in `garrysmod/data/rpai/`.

## Output

```
rtx-remix/mods/ai_pbr/
  mod.usda                         sublayers, one per model (rewritten atomically on publish)
  models/<model key>.usda          over "mat_<HASH>" { over "Shader" { inputs... } }
  textures/<model key>/<sha16>_<digest>.<a|n|r|m|h|e>.rtex.dds
```

DDS names carry a digest of their content, so a texture the runtime holds open is never overwritten; the next publish prunes
unused files. Normals are written in Remix's octahedral encoding. The albedo is published when the upscale is larger than
the game's texture or a preset changed it; otherwise Remix keeps the game's.

- **Identical files in two models** (common accessory sheets) have one hash: one material in the game. The first layer in
  alphabetical order wins it, and `publish` names it. A preset leaves such a sheet to the other layer with `"original": 1`
  for every class on it.
- **Among mods** the first in path order that replaces a hash wins it whole: `!advanced_material_editor` (the player's
  material editor) before `ai_pbr` before a Workshop pack's `pbr_<name>`. The RTX fixes' generated materials (`~gmod_topbr`)
  rank last whatever the names (ADR 0092): an rpai layer for a sheet replaces ToPBR's whole material there.
- **Never replace the engine's shared white texture**, which untextured materials use: it would change every untextured
  surface in the game.

## Limits

- Models come through Model Hotloader, or as a compiled add-on whose material names match the PMX's.
- PBRify was trained on photographs. On painted textures its normals mostly follow painted outlines, flat painted fabric
  stays flat at any strength, and baked shading stays in: height maps are off by default.
- Classes are keyword rules for Chinese, Japanese and English names: check `classes.json` and pin the mistakes.
- Generating a character takes minutes of GPU time: about 8 for 19 sheets of 2048-4096 with DAT on an RTX 5090.
