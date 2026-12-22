# The pipeline, stage by stage

What the scripts in `source/<map>_rtx/tools` do. Script names and numbers are gm_frutiger_aero's, the newest full
pipeline, unless a passage names another map; [README.md](../README.md) lists every map's branch. Read another map's
with `git -C <fork> show <branch>:source/<map>_rtx/tools/<script>` or in its worktree. `<PREFIX>` is a map's environment
prefix (`FRARTX`), `<prefix>` its console and data-folder prefix (`frartx`).

Each pipeline was copied from an earlier one and got the next fixes; the older ones were not mended. Copy the newest,
and open an older one only for its special stage:

| What | From this map on |
| --- | --- |
| A tiling answer keeps its bands (`banded_axes`), `band_audit.py` | gm_fork |
| LOD-clamped VTFs hashed at the mip the game uploads (`lod_skip`) | Half-Life 2 PBR RTX |
| `keep_dat.py` copies instead of hard-linking | Garry's Mall 2 |
| BGR888 hashed as uploaded; solid colours given back their own textures (`mapTextures`) | Vacation Pool |
| Props counted by the skin they are placed with | gm_atmospheric_apartment |
| `seed_ai.py` copies and skips a donor's second pass; the style lock; unlit surfaces; exposure by place | gm_flux2 |
| RGB888 hashes, VTFs with an empty thumbnail, a weather of the map's own, the far sea | gm_thermae |
| RGBA8888 and BGRA8888 hashes, `gen_maptex.py`, even maps written as constants, `gmod_win64.exe` | gm_frutiger_aero |
| The camera's cluster without NikNaks (`RTXMap`), holograms out of the decals, a game's own maps | OMV Dijiang (made beside gm_frutiger_aero) |

## Starting a new map

1. Ask the user: permissions, test install, destination, size, the licence of the map's assets. Subscribe only with
   their OK.
2. Set it up with the script the last maps used, `<map work>/mapkit/new_map9.py <config.json>`. It makes the fork
   worktree on a new local branch, copies the template map's tools, add-on and session helpers under the new names,
   clears the template's data (classifier rules, `overrides.json`, light regions, cameras, generated Lua) and lists the
   identifiers left to check. The config:

   ```json
   {"map": "gm_example", "maps": ["gm_example"], "id": "<Workshop id>", "title": "Example", "prefix": "EXA",
    "paths": "exa_paths", "packed": "example_rtx", "pkg": "gm-example-rtx", "dir": "<map work>/example",
    "branch": "claude/example-rtx", "hashbase": "0xCC"}
   ```

   `new_map9.py` clones Thermae's pipeline. Point a copy of it at gm_frutiger_aero's first (the constants at its top:
   source folder, map, paths module, prefix, packed name, package id, title, hash base); its markers are in that
   pipeline too. `hashbase` starts this add-on's light hashes; the ones in use are listed beside `lightHashBase` in
   gm_frutiger_aero's `sh_config.lua`, and OMV Dijiang has 0xCB.
3. Put in what SKILL.md's "Where the pipelines are" lists: the gate for starts without RTX, NOLOD on the tags, clusters
   from `RTXMap`.
4. Leave out the template's map-specific generators (`gen_classes.py`, `gen_bubbles.py`, `gen_flat.py`, `gen_sheets.py`,
   `gen_city.py`) and its `JOB_OVERRIDES` until this map needs them. Write `oai_tex.py`'s `CONTEXT` (a sentence on what
   the textures belong to) and `pack_mod.py`'s title and description.
5. Extract, inventory, read the contact sheets, write the classifier rules for this map's names.
6. Work through the workflow; keep a record of decisions in the doc page as you go.

## Where things live, for one map

In the fork, `garrysmod/` mirrors the game folder.

```
garrysmod/rtx-remix/mods/<map>_rtx/           the Remix mod: mod.usda, materials.usda (generated),
                                              textures/*.rtex.dds (generated; git-ignored)
garrysmod/garrysmod/addons/<map>_rtx/
    addon.json
    lua/autorun/<map>_rtx.lua                 boots on the map only; scoped engine settings; server parts
    lua/<map>_rtx/sh_config.lua               scoped Remix options, their defaults for restore, sky, sun, zones, mapTextures
    lua/<map>_rtx/cl_main.lua                 settings, sky ownership, exposure, lights, categories, tags, mirrors
    lua/<map>_rtx/cl_skybox.lua, cl_weather.lua   the 3D skybox at true scale and the far sea; the map's own weather
    lua/<map>_rtx/lights.lua, zones.lua, tags.lua, mirrors.lua, skybox.lua, city.lua   generated data
    materials/<map>_rtx/*.vtf                 tag textures (unique Remix hashes; generated, git-ignored)
source/<map>_rtx/tools/                       the pipeline; <x>_paths.py says where everything is
source/<map>_rtx/map_extract/                 the extracted map (the author's files; git-ignored)
source/<map>_rtx/work/                        intermediates, shots, measurements (git-ignored)
docs/<MAP>_RTX.md, docs/<map>_rtx/            write-up, gallery, compare, workshop
<map work>/<name>/helpers/                    session scripts: launch, tours of the original, exposure and tone measurements
<map work>/<name>/package/                    the package and its screenshots
```

`work/` holds `inventory.json`, `textures.json`, `jobs_ai.json`, `jobs_oai.json`, `live_hashes.json`, `tag_hashes.json`,
`composed.json`, `src/` and `src_detail/` (decoded sources, plain and with `$detail` baked in), `ai/<texture>/` (AI
outputs and `done.json`), `ai_dat/` (the kept first pass), `oai/`, `tex/<texture>/` (composed maps), `sheets/`,
`shots/<map>/<label>/`, `perf_*.json`, `ab_*.json`, `package/`.

## The order of a run

| Step | Commands |
| --- | --- |
| list | `extract_map.py`, `inventory.py`, `contact_sheet.py`, `classify.py`'s rules, `tex_jobs.py`; in the game `live_hashes.py`; `tex_jobs.py` again |
| AI | `oai_tex.py --plan`, the requests; `ai_tex.py ..\work\jobs_ai.json`, `keep_dat.py`, `oai_tex.py --prepare`, `ai_tex.py ..\work\jobs_oai.json` |
| hand-made | `gen_tags.py`, `gen_mirrors.py`, `gen_unlit.py`, `gen_selfillum.py`, `gen_flat.py`, `gen_glass.py`, `gen_handmade.py`, `gen_maptex.py` |
| maps | `compose.py`, `band_audit.py`; `grade_sky.py` for a sky of the map's own |
| add-on data | `gen_lights.py`, `gen_skybox.py`; after a tour `helpers/evcmp.py`, `helpers/calib.py`, `gen_zones.py` |
| mod | `<PREFIX>_PRELOAD=1 python build_mod.py`; `pack_mod.py --gma <out>` |

## Stage details

### Paths module and extraction (`<x>_paths.py`, `extract_map.py`, `gma.py`, `bsp.py`)

One small module per map holds every location, the Workshop id and the map names. `extract_map.py` reads the Workshop
`.gma` (by default `steamapps/workshop/content/4000/<id>/*.gma` in the game's library) and unpacks it to
`map_extract/gma/`; for each BSP it writes the pakfile to `map_extract/<map>/pak/`, `entities.json`, `static_props.json`
and the parsed faces (polygons, materials, texinfo) to `work/<map>/faces.pkl`. `bsp.py` reads VBSP v19-21: entities,
pakfile, texinfo, faces (normal from the plane; applying `side` on top flips it twice), models, static props, overlays
(lump 45), displacements, the vis lump (clusters, PVS and PAS rows) and LZMA-compressed lumps (`bspzip -repack`).

### Readers (`vtf.py`, `vmt.py`, `vpk.py`, `mdl.py`, `mdlgeo.py`)

- `vtf.py`: VTF 7.0-7.5 header and top mip of frame 0 to RGBA (DXT decode vectorised, HDR as float).
- `vmt.py`: KeyValues parser with `patch` includes; resolves a texture in the order the game mounts: the BSP's pakfile,
  the Workshop add-on, then the game's own VPKs (GMod, HL2, CS:S content), which `vpk.py` reads.
- `mdl.py`: a model's texture names, `$cdmaterials` and skin families. `mdlgeo.py`: model-space vertices per mesh (LOD
  0), used to size lights from a lamp's lens.

### Inventory and classification (`inventory.py`, `classify.py`)

Every world material by visible face area (without `tools/`), static props and prop entities by instance count and
placed skin, overlays, the worldspawn's `detailmaterial`, the sky faces and an `EXTRA_MATERIALS` list; for each its
shader, texture slots, flags (`$translucent`, `$alphatest`, `$additive`, `$selfillum`, `$surfaceprop`,
`$seamless_scale`, `$color`, `$color2`, ...) and, per texture, where it was found, its size, format, frames and VTF
flags.

`classify.py` is an ordered list of (class, regex) rules over "material name + base texture name", then a `$surfaceprop`
table, then the shader (`UnlitGeneric` is unlit), else `generic`. The first match wins, so this map's rules come first,
specific before general. VBSP's cubemap copies (`maps/<map>/<material>_<x>_<y>_<z>`, `_wvt_patch`) are reduced to the
original name first. A terrain blend's two textures are classed by their own names. A "metal" texture with a mean
saturation over 0.25 becomes `painted_metal`. Classes without AI: skip, decal, unlit, water, emitter, mirror, glass,
glass_frosted, roof_glass, sky_face, screen. `overrides.json` "textures" can pin a class per texture.

### Texture list, hashes and AI jobs (`tex_jobs.py`, `live_hashes.py`)

For every `$basetexture`/`$basetexture2` the map draws, `work/textures.json` gets the predicted Remix hash of every
frame (and of the LOD-clamped mip), size, format, materials and classes, its share of the world's faces, prop instances,
the bump, envmap-mask and `$selfillummask` textures, its flags and its tint. Sources are decoded to `work/src/`; a
material's `$detail` is baked into the AI input (`detail_bake.py`, mod2x at twice the base's size) unless
`JOB_OVERRIDES` says `"detail_bake": False`.

The AI job list, most visible first:

| Texture | Output |
| --- | --- |
| World | 4x the source, at least 2048, at most 4096; tiled. 4096 only from 0.2 % of the map's faces (`WORLD_4K_SHARE`); below 0.01 % (`WORLD_2K_SHARE`) at most 1024 or twice the source |
| Prop | 4x, 512 to 2048; 1024 where a source under 1024 has less than 100,000 units² of instances times surface (`PROP_2K_VIS`) |
| Upscaler | DAT for world textures, lights, signs, sources of 1024 and more and props placed 4 times or more; SPAN otherwise |
| Maps | normal and roughness; height for world floor and masonry classes from 0.01 % of the faces, never plaster, wallpaper or ceiling tiles |
| Left out | no-AI classes, animated textures, sources of 32 px and less; `WORLD_MIN_SHARE` and `PROP_MIN_VIS` limit a map of thousands of textures (Garry's Mall 2: 1,727 jobs of 4,448) |

A `JOB_OVERRIDES` entry sets size, tiling, upscaler, `skip` or `keep` where the rule is wrong. `live_hashes.py` runs in
the session: it writes the material names to `garrysmod/data/<prefix>/`, asks `RemixMaterial.GetAllTextureHashes` for
each and writes `work/live_hashes.json`; the next `tex_jobs.py` merges those that match no prediction. More in
[remix-hashes-and-layers.md](remix-hashes-and-layers.md).

### AI maps (`ai_tex.py`)

Runs in the rpai venv and imports rpai's `ModelRunner` (overlapping feathered tiles, fp16 with an fp32 fallback, halves
the tile when CUDA runs out of memory). Per job: upscale with the 4x model, then Lanczos to the target (only a resize
when the target is no larger than the source); padding of a sixteenth of the side (8 to 64 px), wrapped for tiled
textures and reflected for the rest, cropped off again; the 1x normal, roughness and height models at the output size,
at half size above 4096. It writes `albedo.png` (and `alpha.png`), `normal_raw.npy` (float16), `rough.png`, 16-bit
`height.png` and `done.json`; a job whose `done.json` matches is skipped. `<PREFIX>_AI_TILE` sets the tile (512). On the
RTX 5090: 139 jobs in 2722 s (Modern House, all DAT), 1132 in 5548 s (Backrooms), 442 small ones in 11 minutes (GTA V
Apartment).

### OpenAI colour (`oai_tex.py`, `keep_dat.py`, `seed_ai.py`, `band_audit.py`)

`oai_tex.py` re-renders an albedo with OpenAI's image edit model before PBRify makes the maps, and keeps the answer only
when it scores true to its source ([lessons.md](lessons.md), "AI albedo with OpenAI's image model"). Each answer is a
folder `work/oai/full/<name>/` (`request.json`, `albedo.png` as the model drew it, `meta.json` with its score and
`accept`). Defaults: `gpt-image-2.6-sunburst`, quality high, 6 workers. The key is read from `OPENAI_API_KEY` only.

1. `--plan [--reuse <another remaster's work> ...]` decides per texture: reuse a kept answer of the same Remix hash
   (free), skip what the model cannot improve or nobody sees (lights, decals, sky, signs, artwork, flat or animated
   textures, surfaces under 0.02 % of the map, small props, patterned textures that are not heroes), send the rest:
   heroes (over 1 % of the map) at full size, the others at half, which DAT then doubles. `--estimate` prices the plan
   before anything is sent. Then `<names> --gen full|half` in realtime, the heroes first as a pilot; `--force` sends a
   refused one again. Look at refused answers by eye (near-flat panels fail the score with their layout intact) and at
   accepted ones too: `helpers/oai_grid.py` makes the sheets, `helpers/mark_by_eye.py` records the verdicts.
2. Meanwhile the first local pass, `ai_tex.py ..\work\jobs_ai.json`, for every tiling job at least; then `keep_dat.py`
   keeps its colour in `work/ai_dat/<name>/albedo.png`.
3. `--prepare`: each kept answer at its target size with its source's mean colour and chroma, made tileable when its job
   tiles, as `final.png`, listed in `work/jobs_oai.json`. A tiling answer that kept its layout (luminance correlation at
   least 0.85, edge correlation at least 0.6) takes the first pass along a thin band at every edge (`band`). Any other
   is blended with a copy of itself shifted half a tile, only along the axes where the source has no bands (`offset`,
   `offset across`, `offset down`), its wrap step spread along the banded ones (`seamless`). A kept layout outside
   `band` means its first pass is missing.
4. `ai_tex.py ..\work\jobs_oai.json`: the second pass, the maps made from the finals. A new final does not change the
   job: after a re-prepare, compare the finals' hashes and delete the `done.json` of those that changed.
5. `compose.py`, then `band_audit.py <work dir> [--all]`: for each tiling answer whose source has a banded axis, how
   closely the composed albedo's profile follows the source's, listed under 0.7.

`seed_ai.py <work> <jobs file> <donor work> ...` copies another remaster's finished first-pass results for the same hash
and job, so `ai_tex.py` skips them. The pipelines before the fixes in the first table hard-linked instead, and a second
pass wrote through the links into donors' folders: never seed from gm_csgoagency's, cmdr_office_summer's,
gm_stelliferous's or gm_mallparking's `work/ai` (their raw answers are safe with `--reuse`).

### Composition (`compose.py`)

Per texture, from `work/ai/<name>/` and the originals in `work/src/`, writes `work/tex/<name>/*.png`, recomposed only
when the recipe, class or AI output changed, in parallel (`<PREFIX>_COMPOSE_WORKERS`). An even roughness, metallic or
unlit albedo becomes a constant instead of a map. The keys of a recipe (`RECIPES` by class, `overrides.json` "textures"
by texture):

| Key | Effect |
| --- | --- |
| `rough` (lo, hi), `rough_gamma` | AI roughness normalised to its 2nd-98th percentile, mapped into the range |
| `rough_from_mask` | the roughness pattern from the normal map's alpha (a gloss map) instead of the AI's |
| `normal`, `bump`, `detail` | AI normal strength; the artist's bump map added as slopes; extra relief from the colour's high frequencies |
| `height`, `height_pct`, `height_hp`, `normal_hp` | `displace_in` for Remix parallax (0 none; always 0 on props); the percentiles it is normalised between; high-passes against stains that read as tilts |
| `metal`, `metal_albedo`, `metal_mask`, `metal_lift` | metallic constant; the F0 a bare metal's mean is lifted to; metal by specular mask and grey colour ([game-assets.md](game-assets.md)) |
| `envmask` | how much the material's specular mask lowers roughness, at most 60 % of it |
| `style_lock`, `style_sigma` | the albedo takes its original's colour and tone at the scale of `style_sigma` (0.015 of the side) and keeps only finer detail from the AI; 1 by default, 0 for chrome |
| `albedo_tint`, `match_source`, `saturation`, `exposure`, `albedo_max` | per-channel gain after the lock (sunlit lawns greener); pull of the mean toward the original; chroma and brightness before the lock; a soft ceiling on linear albedo |
| `emissive`, `emit_rects` | emission of a light texture's bright diffuser; the UV parts that are the lamp |
| `emit_selfillum`, `emit_source`, `selfillum_rects`, `selfillum_gain` | emission under the `$selfillum` mask: its brightest texels, or with `emit_source` the original's colours; the UV parts where the mask counts (`[]` nowhere) |
| `backdrop`, `albedo_gain` | the whole colour emits (unlit pictures, screens; 0 for lit distant views, or they glow at night); the albedo beside it, a tenth |
| `legacy_glow` | no emission map: the runtime's legacy path lights the albedo under its alpha ([game-assets.md](game-assets.md)) |
| `micro`, `scan`, `tint_compensate` | a CC0 scan tiled over the surface, high-passed, as relief and grain; the whole surface from a scan; the scan divided by the live tint |
| `transmission` | thin-opaque foliage: a transmittance texture from the albedo, a measurement distance, a scattering albedo in the leaf's own colour (a grey one lights lavender) |
| `puddle`, `damp`, `damp_low`, `desnow`, `puffs` | standing water from a mask; damp patches; wet hollows; a winter map's snow filled in; dandelion clocks |
| `bake_tint`, `max_size`, `inputs` | bake the tint (only where the add-on takes the texture out of DECAL_STATIC); a size cap; extra USD inputs |

Alpha is kept only for translucent or alpha-tested materials (cutouts snapped to 0 and 255 for opacity micromaps); an
alpha that carries an envmap, self-illumination or phong mask is dropped. Normals are written in Remix's octahedral
encoding.

Class ranges in use (roughness; `h` is `displace_in`): wallpaper 0.55-0.80; carpet 0.82-0.99, h 0.0008; ceiling tile
0.82-0.97; plaster 0.70-0.92; concrete 0.66-0.94, h 0.0015; asphalt 0.72-0.96, h 0.003; brick 0.72-0.95, h 0.006; tile
0.08-0.45; marble 0.05-0.22; wood floor 0.28-0.58, h 0.0012; wood 0.34-0.70; metal 0.22-0.58, metallic 0.85; painted
metal 0.30-0.60; stainless 0.06-0.20; chrome 0.03-0.14 at F0 0.62; plastic 0.28-0.60; rubber 0.65-0.92; leather
0.38-0.68; fabric 0.82-1.00; paper 0.70-0.93; ceramic 0.06-0.25; foliage 0.55-0.85; bark 0.75-0.96; ground and grass
0.78-1.00, h 0.006; rock 0.62-0.95, h 0.008; stone 0.70-0.95, h 0.006; snow 0.45-0.80, h 0.004; ice 0.04-0.20; opaque
windows an even 0.035; lamp lenses 0.25-0.55, emission 8; generic 0.42-0.85.

### CC0 photoscans (`micro`, `scan`, `plant_atlas.py`)

Where an upscale has nothing to work from (a 512 px meadow, painted grass, a grain the upscaler turns into blobs), CC0
scans fill in, downloaded once with the user's permission: ambientCG Concrete025, Carpet016, Wallpaper001A, Plaster002,
Asphalt033 and Grass001 (4K-JPG sets), Poly Haven's grass_medium_01. `<PREFIX>_SCANS` names their folder; the earlier
maps' downloads are in the main checkout's `out\bmrtx\cc0` and `out\l3rtx\cc0`. A scan must tile itself.

lestnicha3's `plant_atlas.py` replaces plants in a foliage atlas at the places the model's cards expect them, measured
from the model's UVs: it clears those regions, cuts each scan card by its largest alpha component, trims the scan's
stretched padding, places the cards (mirrored ones with their normals' x negated), and recomputes transmission from the
new albedo. Its `gen_skirts.py` closes a slot under a model's floating lip.

### Hand-made materials (`overrides.json` "materials" and the generators)

Each entry: the `textures` (or explicit `hashes`) it replaces, plus `extra_hashes`, the `shader` (`opacity` or
`translucent`), `maps` (texture files), `inputs` (constants), or `from` another composed material; `drop` removes a
generated entry. With `textures`, `hashes` is ignored: a tag's hash goes into `extra_hashes`. Colour constants are sRGB.
An entry with `"_gen"` is rewritten by its generator; hand-written ones stay.

- `gen_glass.py`: every see-through texture classed glass becomes a thin-walled translucent material (IOR 1.52,
  thickness 0.25) with a diffuse layer, by how Source blended it: an additive pane clear with a 3 % film, an even alpha
  clear with a 5 % film, a patterned alpha (frames, wire, grime) keeps what was more opaque than the pane, frosted ones
  keep the alpha. The tint is what Source let through. `HAND` changes single textures.
- `gen_unlit.py`: a texture whose materials are all UnlitGeneric emits its colour, its albedo a tenth; an animated one
  gets a material per frame hash. Leave out textures that materials tint with `$color` (tag them) and painted glass.
- `gen_selfillum.py`: `emit_source` at the VMT's `$selfillumtint` (`{r g b}` 0-255, `[r g b]` 0-1 and above), capped
  at 3.
- `gen_flat.py`: stand-ins with the recipe's look for textures too small or too plain for the AI.
- `gen_handmade.py`: mirrors that are ordinary materials; day and night tags for a city's `$selfillum` windows.
- `gen_bubbles.py`: a translucent unlit film as Remix's emissive blend (`use_legacy_alpha_state 0`, `blend_enabled 1`,
  `blend_type 6`), Source's own sum.
- By hand: a mirror is opaque, diffuse (0.93, 0.94, 0.94), roughness 0, metallic 1, on a tag; black glass-ceramic (0.03,
  0.03, 0.035) at roughness 0.04.

### Tag textures (`vtfwrite.py`, `gen_tags.py`)

A tag is a small uncompressed BGRA8888 VTF of the add-on's own, bound to a material slot at run time (`SetTexture`), so
those draws get a hash no other texture has and the mod replaces exactly them. `vtfwrite.py` writes it with a full mip
chain and predicts its hash. Rules:

- Pass `flags=FLAG_EIGHTBITALPHA | FLAG_NOLOD`: without NOLOD the hash changes at a Texture Detail below High.
- Bind the slot the shader hashes: the Water shader hashes `$normalmap`, not `$basetexture`.
- Two tags with the same pixels share a hash: flip one texel's low bit, and give a tag of a stock texture a corner texel
  of this map's own, or two maps' packages replace one hash.
- A tag needs only its hash: 64 px is enough, 512 px at most.
- A tag file made after the game mounted its content may resolve to `vgui/white` until a restart.

`gen_tags.py` writes the tags and `tags.lua` for textures the classic defaults list (its `PARTICLE` list, by hand from
`packages/runtime/layers/classic_remix_defaults.conf`) and for shared textures tinted by `$color` (`TINTED`).

### Mod build (`build_mod.py`, `texlib.py`)

Collects the composed materials and `overrides.json`'s entries, encodes every map to
`textures/<texture>_<kind>_<sha1[:10]>.<a|n|r|m|h|e|t|s>.rtex.dds` when that file does not exist, writes one replacement
block per hash into `materials.usda`, rewrites `mod.usda` atomically and prunes DDS files no block uses. A material
whose hashes an earlier one took is left out. `<PREFIX>_DDS_WORKERS` (6) parallel NVTT runs with the Remix Toolkit's
ingestion settings: albedo, emission and transmittance BC7 with gamma-correct mips, normals BC5, roughness and metallic
BC4, height BC4 with the max mip filter. `<PREFIX>_DDS_QUALITY` is `normal` (CUDA) or `production` (the CPU, hours).

### Lights (`gen_lights.py`, `lights_style.json`)

Writes `lights.lua`: rects, disks, spheres (spot-shaped with a cone, softness and focus; shaping works only on spheres)
and cylinders, each with its visibility cluster (probed a little in front of the emitter), its group and whether it is a
night light. Radiance is linear RGB in Remix units.

- **Fixtures** (`FIXTURES`: a lamp model's lens textures, its lit skins, shape, kind): every static prop or prop entity
  of that model placed with a lit skin gets a light on its lens. Troffers become rects the size of their diffuser, tubes
  cylinders, round lamps disks, bulbs spheres; `"below": True` hangs a small light under a lens closed by its lamp.
  Prop-combined lamp models are split by the triangles' connectivity.
- **Emissive brush faces** (`PANEL_MATERIALS`): rects the size of the strip.
- **Light entities no fixture accounts for**: spheres and spots at the mapper's colour. A fixture takes its colour and
  level from the entity beside it (`coloured_weight` limits a strongly coloured one).
- **Level.** `_fifty_percent_distance` scales brightness by (d50 / 128)², from 1/64 to 16; a linear or constant
  attenuation is matched at 384 units (`falloff_match`). Brightness is compressed above `brightness_knee` 1000, radiance
  capped at `max_radiance` 2000 (the radius grows instead).
- **Left out or folded**: fills below `points.min_brightness`, a mapper's fake glow in front of its lamp (`absorb`).
  `max_saturation` pales strong colours, `merge` joins grids of equal lights, `regions` (boxes, first match wins) scale
  a place, `extra` adds what the map lacks, `all_night` makes every light a night light.

`helpers/lights_near.py` and `lights_summary.py` list what stands where. Where VRAD stripped the light entities or a map
has a few lamp models only, a small table of its own does: gm_vacationpool's `gen_lights_vp.py`, gm_abandoned_mall's
`gen_lights_fix.py` (by the lit skin).

### Sky, exposure and tone

- **The RTX package's sky** (`sky = nil`): set no sky option. The Enhanced sky (`rtx.skyMode 2`) is the default,
  Standard (`1`) the player's other choice. The night lights follow the companion's sun through a wrapper around
  `RemixConfig.SetConfigVariable` for `rtx.atmosphere.sunElevation`, which the companion sends under both (ADR 0334).
- **A weather of the map's own** (`cl_weather.lua`): the player's settings `nativeloader_weather`, then the Enhanced sky
  editor's `nativeloader_sky_look_*`, `nativeloader_sky_style_ground_color` and `nativeloader_sky_own_look 1`, set at
  `Initialize`, backed up in a data file and put back at `ShutDown`.
- **A sky of the map's own**: a sky file, or `rtx.skyMode 0` and an API sun. `SunDirection`'s azimuth is where the sun
  stands: the `light_environment`'s yaw plus 180. Remix's physical sky takes `rtx.atmosphere.sunRotation` = 90 minus the
  azimuth. A colour-correction table goes into the sky's faces (`grade_sky.py`) and, as a gain, into
  `rtx.tonemap.colorBalance` (`helpers/lut_fit.py`). Whatever belongs to that sky (fixed exposure, haze) sits in
  `withSky`, so the player's own sky gets the package's values.
- **The 3D skybox at its true scale** (`gen_skybox.py`, `cl_skybox.lua`): world = scale x (skybox point - sky camera),
  props at their `modelscale` times the scale, displacements decoded, terrain blends split per triangle or drawn in
  their dominant texture, the copy of the playable area left out. `CONFIG` holds each map's room and footprint. It steps
  aside while the companion shows the map's own sky with its 3D skybox (`NATIVELOADER_SKY.mapSky().threeD`).
- **Exposure by place**: `helpers/evcmp.py <original label> <tour label> --json` gives the EV each camera needs,
  `helpers/calib.py` writes `tools/exposure.json` (pass the table the tour was shot with as `--base`), and
  `gen_zones.py` gives each visibility cluster the EV of the nearest camera that sees it. The add-on eases
  `rtx.tonemap.exposureBias` at 2.5 EV a second. Two rounds bring the median within 0.05 EV. `exposureFollowsDay` fades
  the bias with the daylight under the open sky; `exposureOffset` lifts every place.
- **Tone**: `helpers/tm_ab.py` shoots the nine operators (0 None, 1 ACES Hill, 2 ACES Narkowicz, 3 Hable, 4 AgX, 5
  Lottes, 6 Psycho17, the package's default, 7 GT7, 8 Neutwo) live, `helpers/tmcmp.py` compares them with the original
  at equal brightness. Then `rtx.tonemap.colorGradingEnabled` with `saturation` (near linear) and contrast 1 (steep:
  leave it), bloom `burnIntensity` 0.6, vignette 0.25 from 0.8 with softness 0.4.
- **Haze** only where it belongs to the map: `rtx.volumetrics.froxelMaxDistanceMeters` up to the view (300 cost nothing
  measurable), a "metre" being 100 units; zones by place.

### Mirrors (`gen_mirrors.py`)

gmRTX removes every `func_reflective_glass` whenever one is created (Source's planar reflection breaks a Remix frame).
The script takes the reflective faces from the BSP's brush models at the entities' origins, writes them to `mirrors.lua`
and a tag texture. The add-on draws the quads with an `UnlitGeneric` material on that tag; the mod makes the tag
silvered glass and the path tracer does the reflection.

### Visibility

Two independent cullings take geometry out of the ray-traced scene, and the RTX package turns the client's off: its
session starts with `r_novis 1`, `rtx_patch_forcenovis` keeps the whole map drawn whatever `r_novis` says, and
`rtx_patch_frustumcull_engine` and `_client` send every prop behind the camera too. The server still sends a client only
the entities in the player's PVS (from a typical spot in Modern House a fifth of the map).

- **The server's side**: Modern House's `gen_vis.py` picks the fewest points whose PVS rows cover every cluster (31
  there) and its server hook adds them with `AddOriginToPVS` in `SetupPlayerVisibility`. Take both over when doors,
  glass or props of other rooms matter.
- **`<prefix>_vis`**: `all` (the package's whole map), `pas` (`r_novis 0`, `rtx_patch_forcenovis 0`, `rtx_patch_vis_pas
  1`, then `RTX_SyncPatches()`: every PVS lookup returns the PAS row `vvis` stores beside it, for the server too),
  `pvs`. On the public and dev branches' engine (`gmod_win64.exe` at the root) the add-ons take `pas` as `all`: the user
  reported that it culled too much on gm_concretecity there (2026-12-11; the cause was not looked for). So a room of the
  3D skybox showed there as a miniature unless its props were hidden, until the package of 2026-12-22, which leaves the
  room out itself (`rtx_patch_hide_skybox_room`).
- **`<prefix>_cull 1`**: both frustum patches to 0, ten seconds after the map's entities exist, so the props around the
  spawn are in the scene. Remix's object anti-culling keeps a static prop once seen; a prop not yet seen casts no
  shadow, and moving or skinned ones are never kept.
- The engine recomputes the visible set only when the view enters another cluster: judge a change after moving the
  camera to another room.

ADR 0401 (2026-12-16) made props cheaper: gm_frutiger_aero's 3,738 static props went from 109-117 to 36-42 ms a frame at
4K in a menu start. Measure before choosing a default.

### The add-on (Lua), behaviour only

- **Nothing without RTX** (ADR 0395). An off switch such as `-nonativeloader` leaves the add-on mounted and the loader
  idle, so the autorun decides itself. No pipeline's autorun has this yet; it goes before any setting, hook, `include`
  or console command:

  ```lua
  if SERVER then
      AddCSLuaFile(...)   -- the client files, as below
      -- a local game whose loader did not start RTX; a dedicated server (no companion) keeps its parts
      if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end
      ...
      return
  end
  -- the client: no companion means no RTX; the verified multiplayer initializer runs it on servers
  if not (NATIVELOADER_VERIFIED_MULTIPLAYER or NativeLoaderRTXStart and NativeLoaderRTXStart()) then return end
  ```

  Check it with a start through `-nonativeloader`: no line of the add-on in the console, `r_3dsky` and the other scoped
  settings as the player had them.
- **Autorun.** Server: `AddCSLuaFile` for the client files and the generated data; fake lights and rain removed and
  named light entities followed at `InitPostEntity` and `PostCleanupMap` (state per entity, published per name once a
  tick as `SetGlobal2Bool`). Client: returns unless `game.GetMap()` is one of its maps; answers `RTXWater_MapProfile`;
  sets a list of scoped engine settings, each saved, applied at autorun, `Initialize`, `PreRender` and `InitPostEntity`
  and put back at `ShutDown`; takes gmRTX's three light-updater hooks (`Think/RTXReady_RTXLightUpdater`,
  `Think/RTXReady_DynamicLightUpdater`, `PostDrawTranslucentRenderables/RTXReady_RenderLightUpdaters`) out while the map
  runs, without touching the player's `rtx_lightupdater`; boots at `InitPostEntity` when `RemixLight` and `RemixConfig`
  exist.
- **Reloading from the menu bar, not a command** (ADR 0361). The add-on also runs on other people's servers, where an
  anti-cheat takes a console command whose name contains `x_reload` for a cheat, and every `<prefix>_reload` does. Nearly
  every pipeline's autorun still registers one, gm_frutiger_aero's too: in the copy, replace it with an entry in the
  spawn menu's **RTX Remix** menu, as [gm_construct's
  patch](../../../docs/handover/gm-construct-rtx-menu-reload.patch) does.
- **Scoped engine settings**: `r_drawstaticprops 1` (a fresh RTX start once had it at 0), `r_3dsky 0`,
  `rtx_api_map_lights_autospawn 0`, the visibility settings above. Not `r_forcehwlight`.
- **`sh_config.lua`**: the Remix options to set (`rtx.ignoreGame*Lights True`, `rtx.fallbackLightMode 0`, tone, bloom,
  post effects), `withSky`, `fast`, a `defaults` table to restore from (`RemixConfig.GetConfigVariable` reads the files,
  not the live value), the sun, zones, `hashes` (hide, untint, sky, notSky, glass), `mapTextures`, `noDetail`, `opaque`,
  `lightHashBase`. Only options on the RTX package's list for Lua take effect; the console says "refused" for the rest.
- **`cl_main.lua`** starts 3 s after the map: binds the tags, mirrors and the city's day or night textures, applies the
  options (again three times over the first minute), clears Light2RTX's lights, creates its own through
  `RemixLight.Create*`, puts back solid-colour textures, categories and opaque floors (again every 2 s for two minutes,
  then every 30 s, since gmRTX's categoriser runs late), logs one `created: ...` line, and on `ShutDown` puts everything
  back. The light manager runs twice a second and on a cluster or switch change; a `viewPos` override lets tours light
  the held camera. World materials are left alone at unload.
- **Generated data** (`lights.lua`, `skybox.lua`, ...) is read with `file.Read(..., "LUA")` and compiled. A server
  refuses to send a client file over 64 KB compressed (ADR 0418): split a bigger one.

### Game drivers and helpers

- `game.py`: console text as a `WM_COPYDATA` message to the game's `Valve001` window, only to a process of the
  configured install (`<PREFIX>_GAME`, the PoC by default); Lua through `lua_run_cl` or `lua_run` reading code from
  `garrysmod/data/<prefix>/`, answers as JSON there; screenshots by capturing the window (`<PREFIX>_CAPTURE=jpeg` uses
  the engine's command); the camera through `RTXAgent.View`; `place_player` moves the noclipping player, since the
  server sends entities by the player's area.
- `stock.py on` turns the add-on off and rewrites the mod's `mod.usda` without its sublayers (Lua may not switch
  replacements off); `--all-vis` hands the visibility back too; `off` restores.
- `stackprof.py` suspends and unwinds the game's threads with dbghelp and names Remix functions from `d3d9.pdb`;
  `loadprof.py --no-restart` profiles the stalling part of a load. `restart.py` starts the game with a script only the
  old classic install had: use the session helpers ([testing.md](testing.md)).

### Deploy and package (`deploy.py`, `pack_mod.py`)

`deploy.py`, with the game closed, copies the add-on and the mod into an install as real files (textures as hard links
on the same volume), removes a development junction first (the link only) and files the build no longer has. Never copy
over a folder the loader deployed from a package: it puts its own files back at the next start (ADR 0035).

`pack_mod.py [--budget BYTES] [--gma OUT] [--dry-run]` copies the mod to `work/package/<packed name>` with textures
named `t/<10 hex>.<kind>.dds`, one file per distinct map, and packs it with the add-on through this repository's
`tools/package_content.py`. While the mod fits the budget every file stays whole. Otherwise a DDS leaves out its top
mips (no second encode) by what shows: world textures 4096 from 0.2 % of the faces, 2048 from 0.1 %, 1024 from 0.01 %,
512 below; props by texels per unit of their model's box, 16 down to 2; the game's own size kept for the fifth of
textures seen most; normal maps one size below their colour except on the largest surfaces, the other maps too. It stops
unless every asset a layer names is inside and every texture is named by a layer. The packed folder has a name of its
own: under the full build's, a package would take over a full build placed by hand. A mod of more than about 5,500 files
goes into `.usdz` archives (workshop-content-pack's `texture_archives.py`, ADR 0340).

## Special stages of single maps

- **gm_poolrooms**: `gen_tile.py` (a 512 px tile sheet rebuilt procedurally at 4096), `unwrap_stretchy.py` (faces that
  rely on `$seamless_scale` unfolded at the real tile size and drawn from `data_static/`), `openings.py` (rect lights
  from the white void faces behind windows). Its caustics (`gen_caustics.py`, `gen_caustic_mesh.py`) are the kind of
  layer the user has since asked to leave to RTX Water.
- **OMV Dijiang**: `game_pbr.py` makes each replacement from the game's own maps through the author's binding of Source
  to game materials; `gen_corona.py` and `skybox.lua` draw the 3D skybox's additive effects at their true place;
  `holograms.lua` and `gen_holograms.py` take floating holograms out of the decals; `tools/desk`, `tools/coll` and
  `tools/rev4` edited the compiled map itself.
- **Frutiger Aero**: `gen_classes.py` (recipes from the author's VMT settings), `gen_sheets.py` (one material for a
  sheet of several textures).
- **Site 19** (`claude/site19-rtx`): four maps and a server's props and characters: `inventory_content.py`, bump maps
  decoded from SSBump and DXT5nm, 17 floors preloaded (`work/preload_floors.json`).
- **Half-Life 2 PBR RTX**: no map at all ([game-assets.md](game-assets.md)).

## Reusable as-is and map-specific

Reusable under this map's names: the readers, `texlib.py`, `vtfwrite.py`, `ai_tex.py`, `oai_tex.py`, `keep_dat.py`,
`seed_ai.py`, `band_audit.py`, `tex_jobs.py` (its thresholds), `live_hashes.py`, `compose.py` (the engine; the recipes
are a look), `build_mod.py`, `pack_mod.py`, the `gen_*` generators with their lists emptied, the drivers and the
helpers.

Map-specific: the paths module, `classify.py`'s first rules, `overrides.json`, `JOB_OVERRIDES`, `CONTEXT`, `FIXTURES`
and `lights_style.json`, `gen_skybox.py`'s `CONFIG`, `cameras_<map>.json`, `workshop_<map>.json`, `gallery.json`,
`exposure.json`, and in the add-on the map names, `sh_config.lua` and the map's fixes.
