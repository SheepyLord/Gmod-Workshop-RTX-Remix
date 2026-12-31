# Lessons from the remasters

Each entry: what you would see, why, what fixed it, and where and when it was found (local dates). PR =
gm_poolrooms (2026-10-26), BR = the Backrooms maps (2026-10-27/28), MH = modern_house (2026-10-27/29),
L3 = lestnicha3, an open-air island under the physical sky (2026-11-08/09), BM = gm_brmovie_complete, the
A24 Backrooms Movie map: a store with its parking lot, office halls, a pit, 1677 light entities
(2026-11-09), and its 100K update with twice the props and lights (2026-12-23), CF = gm_construct and gm_flatgrass, GMod's own maps, a tag texture on every material
(2026-11-09/10), AG = gm_csgoagency, CS:GO's Agency: offices on a high floor of a tower in a city, every
albedo re-rendered by OpenAI's image model (2026-11-18/19), OF = cmdr_office_summer, CS:GO's cs_office in
summer: offices, a courtyard and streets, the OpenAI stage planned per texture and run as a batch
(2026-11-20), ST = gm_stelliferous, a space station in orbit with 2189 light entities and its own orbit
skybox (2026-11-20), MP = gm_mallparking, an underground mall's parking garage with standing water
(2026-11-21), FK = gm_fork, a town in a river valley on a map of the largest size (2026-11-22), BO =
gm_boreas, a snowy landscape of that size over an underground research base (2026-11-22), HP = Half-Life 2
PBR RTX, the game's own weapons and spawnable items (2026-11-26; `game-assets.md`), AH = Atmospheric House, a
furnished two-storey house closed in black panels (2026-12-01), GM = gm_gmall_2, Garry's Mall 2: a mall of 42 stores by as many mappers, 4,448 textures (2026-12-02), VP =
gm_vacationpool, Vacation Pool: a motel's indoor pool and hot tub in a sunroom hall, 132 textures (2026-12-06), AM = gm_abandoned_mall, an abandoned mall's two-storey atrium under a broken
skylight, 163 textures (2026-12-06), AA = gm_atmospheric_apartment, a loft apartment of The Sims 2 furniture among
tower blocks, 195 textures (2026-12-06), CA = gm_converted_apartment and its empty version, a loft in a converted
building with a yard and a road, CS:GO, INFRA and L4D2 assets, 154 textures (2026-12-06), FX = gm_flux2, an
abstract exploration map of 50+ rooms floating in a void, joined by teleports, 731 textures (2026-12-08), GA = gm_gtav_mp_apa_06 and its empty version, GTA Online's
high, mid and low apartments and a garage ported from GTA V, 655 textures (2026-12-08/09), CC = gm_concretecity, brutalist terraces of HL2 concrete over a void under a stormy dusk, 93 materials (2026-12-10), CR =
gm_construct_renovation, a modern district of white cladding and orange panels round a park, a mall and a metro under GMod's painted day sky, 256 materials (2026-12-10), TH =
gm_thermae, the user's own map: a city of bathing halls in glazed tile and turquoise pools above and below the sea, 371 materials over 30 textures (2026-12-12), OD =
gm_omv_dijiang, OMV Dijiang: Arknights: Endfield's ship base, built for GMod from the user's exports of the game, its PBR the game's own maps, a planet in its 3D skybox (2026-12-16). FA = gm_frutiger_aero, Frutiger Aero: the user's own map, a seaside city of glass and white in the Frutiger Aero style, its finishes set in its own VMTs, a globe and the Blue Hour terminal under the sea, 917 materials over 350 textures (2026-12-16).

## Getting the map

**A remastered map's update: match by the pixels, not the names** (BM, 2026-12-23)
- The 100K update drew 1,209 colour textures against November's 807; 591 had the same Remix hash under old or new names.
  `reuse_november.py` keeps their composed materials (571) and lists the rest for `compose.py --only-file`; `seed_ai.py`
  takes other remasters' AI results for the same pixels (43). Kept entries still need this map's hash lists and paths, and
  today's recipes: 20 were made again (a bump map read wrongly, lawns taken for leaves).
- Two DAT processes beside a running game filled 31 of 32.6 GB of VRAM and slowed each other: one at a time, small props
  through the light upscaler in a second process.

**The author's own shader settings set the materials** (FA, 2026-12-16)
- A map whose author tuned every VMT carries its look in them: `$envmaptint` is the strength of a sharp cubemap
  reflection, `$surfaceprop` the material, `$translucent` the glass, `$selfillum` the glow, UnlitGeneric what Source
  draws at its own colour, and Poly Haven conversions keep their measured roughness in the normal map's alpha
  (`$normalmapalphaenvmapmask`). gm_frutiger_aero's `gen_classes.py` writes one exact rule per texture into
  `classify.py` from them, and the recipe changes into `overrides.json`. A sharp reflection of a few per cent is a
  smooth dielectric seen face on, so the tint maps to roughness on a log scale (0.01 -> 0.7, 0.065 -> 0.22, 0.1 -> 0.15,
  0.25 -> 0.06), bounded per class (sand, rock, cloth and paper stay rough whatever their tint). `compose.py`'s
  `rough_from_mask` takes the roughness pattern from such a gloss map instead of the AI's guess.
- The rules must match the texture at the end of `classify()`'s key (`"<material> <texture>"`): `r"(?:^|\s)<tex>$"`.
  Anchored at the start they matched only materials named like their texture (the lawn's `field` and `widefield` drew
  `pasture` and fell to a generic rule).

**Source's exaggerated floor reflections** (FA, 2026-12-16)
- Source added a third of the cubemap to the polished marble ($envmaptint 0.31-0.43). Physically a dielectric reflects
  4 % face on: at roughness 0.04 the floors read matt white under RTX, where the original mirrors the sky and the arches.
  A fifth metallic (F0 = 0.04 + 0.2 x (albedo - 0.04), about 0.18) brought the reflections back and kept four fifths of
  the diffuse white; the whites also took the sky's blue again (chroma 9 -> 26 against the original's 36).
- Nothing below roughness 0.035: under it the runtime takes its perfect-mirror path (gm_csgoagency's specks). Clamp the
  recipe's lower bound, whatever the tint says.
- Chrome drawn in Source as a dark base under a strong cubemap needs its metal reflectance (`metal_albedo` 0.62); the
  style lock, which pulls every albedo back to the original's colour, undid it: `style_lock` 0 for such metals.

**RGBA8888 uploads as BGRA** (FA, 2026-12-16)
- Like RGB888 (uploaded as BGRX), an RGBA8888 VTF reaches Remix with red and blue swapped: none of gm_frutiger_aero's 66
  RGBA8888 textures (creatures, the jellyfish's layers, stained glass, grass blades) got its replacement until
  `tex_jobs.top_mip` swapped them (checked against four live hashes). `helpers/hash_why.py` sorts a live-hash mismatch
  into the fixer's render targets, a lower mip, or unexplained.

**The loader's placeholder on solid-colour materials** (FA, 2026-12-16)
- Besides the RTX fixes' `rtx_solidcolor_<material>_rt` (Vacation Pool's lesson), a solid-colour material can show the
  loader's `_nativeloader_inert_rt_v1` until its render target is first drawn: one texture and one hash for all of
  them. 365 of the map's 917 materials sat on one or the other (the plaza's porcelain came out charcoal, the glass got
  no glass). `KeepMapTextures` now undoes both, and `gen_maptex.py` lists every material of every solid-colour texture
  (the decoded source's texels all equal), not only those a session reached. Drop both kinds from `live_hashes.json`
  before `tex_jobs.py` merges it: the placeholder's hash would key one replacement to hundreds of materials.

**Meshes over 32,767 vertices: drawn by the RTX package** (FA, 2026-12-16)
- Garry's Mod's software draw, which the RTX package uses, refuses a model group (one material's geometry) of 32,768
  vertices or more. gm_frutiger_aero's globe (38,095 vertices), escalators (34-35 thousand) and sculpture's arms
  (55,903) are one-bone `$staticprop` groups that the RTX fixes' hardware draw refused too, until ADR 0400 (the fixes'
  twenty-fourth native patch, `rigid-groups`): now drawn. Its fish schools (several bones) were drawn already, once
  the fixes' model reload after a map's start certified them (ADR 0053).
- Check a model with `tools/qa/oversized_groups.py <model.mdl>`: each group's verdict (`hardware, one bone`,
  `hardware, certified`, or `not drawn` and why: flexed, no hardware skinning data, a strip's missing slot). Only a
  `not drawn` group needs work, and then in the model (split the mesh), not as a Lua copy in the map's add-on.
- The Frutiger Aero remaster's add-on had redrawn the globe and the escalator and sculpture meshes as Lua meshes; the
  copies went with ADR 0400. `r_hwskin_debug 1` for a few seconds prints each scoped hardware draw
  (`Scoped HW safety draw: vertices=... bones=...`): all seven of the map's groups, the fish schools' too.

**Stylised maps: spend the AI where the detail is** (FA, 2026-12-16)
- The OpenAI plan proposed 91 requests (about $7) for a map drawn in soft gradients and flat enamels; 15 photographic
  surfaces went (marble, tiles, sand, rock, grass, plaster, wood, corals), $2.10, 13 kept. The local stage skipped 37
  stylised textures (stand-ins twice their size by `gen_flat.py`), and props' maps stay within twice their source
  (`max_size`): a 512 px leaf's 2048 set was 18.7 MB. Constant roughness goes into the material, not a texture
  (`compose.py`): the 136 unlit pictures' roughness maps were 100 MB. The mod went from 2.16 to 1.5 GB.
- The AI height map gave each glazed tile a wavy blotch; high-passed it kept a grain, clipped to the grout it pitted the
  faces. Flat glazed tiles get no parallax; sand, lawns and wood floors do.
- An opaque UnlitGeneric named glass (the domes' `smoked`) is unlit to `gen_unlit.py` and backdrop to `classify()`: leave
  it out of both (`LEAVE`, a skip job) when `gen_glass.py` HAND makes it glass, or its emissive entry wins the hash.

**Sharing the GPU with another session** (FA, 2026-12-16)
- `ai_guarded.py` pauses the local AI while any game runs, another session's included: it stood still for 40 minutes.
  Ask that session for a gap (SendMessage to it; ListAgents names it) and give the GPU back with a message when done.

**Pools: RTX Water alone** (TH, 2026-12-12/13)
- The RTX package's water (RTX Water) picks its type by the water material's `$fogcolor`: a tiled swimming pool's
  blue-green fog matched "Ocean", a deep blue. The map's add-on answers the hook `RTXWater_MapProfile` (map name) from
  its autorun file, before RTX Water reads the profile; the player's own choice in RTX Water's menu still wins. Over
  a turquoise mosaic the user chose Clear spring, calm (`{ type = "clear", waves = "calm" }`): clear water lets the
  mosaic give the colour; the pool type tinted it a bright cyan (gm_poolrooms keeps pool).
- The map drew its pools' light net as an animated detail texture (Remix draws no `$detail`). A first build rebuilt it
  as an additive mesh layer on the pool floors; the user asked for it gone, "let RTX water handle everything". Leave
  water, its waves and the light under it to RTX Water: no layers or effects of the remaster's own.
- Keep such textures out of the detail bake (`JOB_OVERRIDES` `detail_bake: False`): baking froze one frame of the
  caustics into the pool mosaics, and a dial floor's ring (`$detailscale` 1/20, one material's) onto every tile that
  shares the base texture.
- The image model painted caustics into both pool mosaics and darkened a woven porcelain's stripes: refuse such
  answers by eye even when the layout score accepts them. One request of seven kept ($0.88).

**A map's own weather on the RTX sky** (TH, 2026-12-13)
- The user prefers the RTX package's sky over a map's painted skybox, with a weather designed for the map. The package
  has no per-map weather: the add-on (`cl_weather.lua`) sets the player's own settings at the game's start on the map
  (hook `Initialize`, after every autorun made its convars): `nativeloader_weather clear` (no rain; the Standard sky's
  look), then, a tick later, the Enhanced sky editor's look keys (`nativeloader_sky_look_<key in snake case>`) and its
  ground colour (`nativeloader_sky_style_ground_color`, the sea past the map's edge) and `nativeloader_sky_own_look 1`.
  A weather change writes that weather's look into the editor (ADR 0333), so the weather goes first.
- What was there is kept in a data file and put back at `ShutDown` (weather first, then the look, then "My own
  look"), or at the next start of another map after a crash; if the player changed the weather or "My own look" on
  the map, nothing is put back. Verified in two PoC sessions: 49 settings back.
- Designing it against the map's sky (`tianxi_sea`, a painted noon with cumulus along the horizon): any aerosol or
  height fog above clean air greyed the blue in the A/B; low cloud bases (500-700 m) put big heaps overhead, 1.1 km
  bases kept them small while far ones crowd towards the horizon. The PoC's archived sky was Standard
  (`nativeloader_sky_enhanced 0`): switch Enhanced on for such a test and put `client.vdf` back after.
- Under the RTX sky the exposure is Remix's auto-exposure plus a bias by place (as on gm_construct_renovation): the
  fixed exposures made for the painted sky were dropped and three calibration rounds took the median to +0.01 EV.
  Without the painted sky's own haze settings (a froxel grid out to 300 m) the package ran 17.9 ms a frame at 4K
  against 24.9.

**A 3D skybox at sea level: the sea out to it** (TH, 2026-12-13)
- A skybox room's far city can stand in a sea the 2D sky paints (gm_thermae's room has no water of its own, its sky
  camera at the world's sea level). At true scale under the RTX sky the arches stood on the sky's flat ground and the
  map's sea ended in a dark line at its edge: survey the room straight from the BSP (faces, static props, brush
  entities) before assuming its water is missing from the generator.
- The fix lays the sea on: a ring of water and of the map's own sea floor from the map's water rectangle (its water
  faces filled 910.6 of 912.3 Mu2 of their bounding rectangle, the floor the same) out to 400,000 units, 16
  triangles (`cl_skybox.lua`, `M.BuildFarSea`). The water is an `UnlitGeneric` with RTX Water's own tag texture for
  the type and waves it shows (`RTXWater_Data.types[s.type].tags[s.waves].texture` from `RTXWater.GetState()`,
  texture coordinates x and y over its repeat), which RTX Water's Remix mod turns into the same water material in
  either core; it follows the player's RTX Water menu every 2 s, and with no RTX Water there is no far sea. Each
  triangle runs clockwise seen from above, as RTX Water emits its own surface.
- No seam at the map's edge in the PoC's views, no frame time measurable. A session-to-session colour score moved by
  about 1.5 with the drifting clouds: compare a change inside one session (here `thrrtx_farsea` 0 and 1).

**The author updated the map: rebuild what is keyed to the BSP** (TH, 2026-12-13/14)
- The user tested the package on a newer build of their own map (198.5 MB against the 182.8 MB the remaster was made
  from) and reported a grey city, a dark band at the sea's edge and a missing skyline. Before changing anything, diff
  the map files: here only the sky faces and two water textures changed (the PBR still applied), but the visibility
  clusters went from 1,178 to 1,275, so the add-on's lamps and its brightness by place (both keyed to clusters) landed
  in the wrong places, and the 3D skybox room had moved and gained a city of 61 models. Re-extract, then regenerate
  lights, zones, tags and the skybox, and shoot the original's frames again.
- A map's own client Lua ships in its `.gma` (`lua/autorun/client/...`), not in the BSP: this one added the switch
  `thermae_skyline`. Honour such a switch in the add-on that redraws what it controls.
- A stepped sea edge with walls and no bottom (z -192 down to -1152) is hidden by Source's water fog; under RTX
  Water's clear water it shows the void as a dark band. Lay a floor at the drop-off's depth under the steps.
- Distant blocks with baked atlases on `UnlitGeneric` (shading painted in at about 55 % grey) come out blue-grey when
  the path tracer lights them again. Lift the atlases towards white (sRGB out = 1 - (1 - in) x 0.4) as lit albedo
  (`gen_city.py`): white in the sun, and still dark at night, which an emissive look would not be.

**"Very white and bright": whites and highlights, not the mean** (TH, 2026-12-14)
- The calibration matched each place's mean brightness, yet the user found the city grey. With the user's 40
  screenshots (no camera positions) and the map's own frames at the tour cameras, compare statistics that do not need
  the same views (`helpers/look_stats.py`): the colour of each frame's brightest fifth of non-sky pixels and the 97th
  luminance percentile. Lottes left the architecture cream (228 218 203 against 228 228 228) and the top 3 % at 0.87
  against 0.94.
- At +0.4 EV over the calibrated match: Neutwo 245 243 238 and 0.96 unclipped, ACES 234 232 227 and 0.91, Lottes
  cream, Hable and GT7 clip. Neutwo pales colour this bright: saturation 1.25 brought the sky back. The add-on's
  `exposureOffset` lifts every place over its calibrated bias.
- The Enhanced sky's ground colour lights the scene from below: a turquoise "sea" ground tinted the white walls. Keep
  it near neutral and lay real water past the map's edge instead.

**RGB888 textures and an empty thumbnail** (TH, 2026-12-12)
- A VTF 7.2 whose low-resolution thumbnail is 0x0 DXT1 stores no thumbnail bytes; a reader that counts the minimum
  block (8 bytes) misreads every texture (`vtf.py`).
- RGB888 textures upload as BGRX with red and blue swapped and X = 0: the top mip's hash is over that layout
  (`tex_jobs.py`). Verified on three live hashes.

**Production BC7 is the CPU's** (TH, 2026-12-12)
- `nvtt_export --quality production` encodes BC7 on the CPU: six 4096 sky faces ran over 40 minutes at six cores each
  without finishing, while the normal quality (CUDA, the default) builds the whole 700 MB mod in minutes. On
  modern_house production took about 3 hours for 490 files, for no visible gain (2026-10-27). Release builds stay at
  normal; `THRRTX_DDS_NORMAL=<prefix,...>` keeps chosen textures at normal in a production build.

**A lantern of porcelain** (TH, 2026-12-12)
- A glowing porcelain ribbon (the map's self-illuminated ceramics): emissive 6 with a warm subsurface transmission
  (distance 0.06, albedo 0.95 0.78 0.5) and a sphere light of 360 units inside it with a share of the haze; the
  original's light shaft cards (`ray_*`) stay unlit backdrops.

**Light hotspots that are props' lamps** (TH, 2026-12-12)
- Blue blobs between a gallery's fins were a row of the map's light entities between props (the fins are models, not
  in `faces.pkl`, so a wall-distance check finds nothing). A larger sphere (4 to 14 units, the same power) did not
  soften them; they read as accent light and stayed. To find such lights, project every light into a tour camera's
  frame.

**The gma tools refuse an old Workshop item: "LZMA output exceeds its declared size"** (AG, 2026-11-18)
- An item uploaded years ago (1280291772, 2017) is a legacy `.bin`: one LZMA stream in the "alone" format
  (13-byte header) whose decoder runs past the declared size. Decode it with Python's `lzma`
  (`FORMAT_ALONE`), cut the output at the declared size, check the gma's CRC, then read it as a gma.

**Region anchors from the map's soundscapes** (ST, 2026-11-20)
- The `env_soundscape` origins name a map's regions (on gm_stelliferous: hall, labs, servers, offices,
  bridges, pool, core, outside, hydroponics, maintenance, warehouse; 98 of them) and the teleport
  destinations its arrival points. Dropped to the floor in game, turned to the longest open sightline and
  centred between near walls they gave 29 usable cameras across 12 regions (`anchor_cams.py`). Backing a
  camera up to the wall behind it put half the views against a wall or a wall lamp: back up at most 120
  units and centre it in a corridor.

**Cameras on an outdoor map of the largest size** (FK, BO, 2026-11-22)
- `survey.py` samples brush floors, so displacement terrain gives it almost nothing, and its height cut assumed
  the skybox room above the map (both maps keep theirs below). `place_cams.py` (FK's tools) takes the
  `env_soundscape` origins (the mapper's regions: interiors, tunnels, shore, heights) and a 1024-unit ground grid
  traced down from the sky to the ground or the water; a grid view takes the region of the nearest outdoor
  soundscape. Leave out anchors under water (FK's shore soundscapes sit on the sea bed) and views inside a
  tree's canopy; look at the stock tour's sheet before keeping a camera.
- A legacy item's download (`<id>_legacy.bin`, FK's 65 MB) decoded as AG's above: a 199 MB gma.

## GMod's own maps: gm_construct and gm_flatgrass

**The mod loads and none of its replacements apply: an `@` in a file name** (CF, 2026-11-10)
- Symptom: `Adding asset search path` and `filewatch: installed` for the mod as usual, live hashes equal to the
  `mat_` names, yet replacements on or off changes nothing, not even a constant-colour test material.
- Cause: one DDS was named after a variant, `florescentlight01a@housing`. An `@` ends a USD asset path early, and
  USD dropped the whole `materials.usda` without a line in `remix-dxvk.log`. Two tells: the mod's material pass took
  1 ms (about 100 ms for a working map mod, from `Adding asset search path` to the next line), and the resident bytes
  under `[RTX Managed Textures]` stayed at the game's own.
- Fix: keep DDS names to `A-Z a-z 0-9 _ . -`. workshop-content-pack's `check_pack.py --mod <mod folder>` names the
  line ("an asset path not closed on its line"). A hot reload does not bring the layer back: restart the game.

**No sun anywhere on the map, in stock GMod RTX as well** (CF, gm_construct, 2026-11-10)
- Symptom: the park lit by the blue sky alone, no shadows; the sun's elevation and intensity and the clouds changed
  nothing, and the direct-light debug views stayed black.
- Cause: the 3D skybox room, sealed and 10,000 units over the park, which gmRTX's `r_novis 1` draws as world geometry
  (BM's floating terrain, "Lights and sky"): its ground shades everything under it. gm_flatgrass, whose room lies
  below, does not show it.
- Test: hold a plate over open ground (`ents.CreateClientProp`, `models/hunter/plates/plate4x4.mdl`) and look for its
  shadow. Fix: draw by the PAS, which holds no such room; the map also ran faster than stock (5.9 against 7.9 ms). On
  the x86-64 branch's engine only: "The PAS on the public branch's engine" below.
- Since the package of 2026-12-22 the whole-map drawing leaves that room out itself (`rtx_patch_hide_skybox_room`,
  repository ADR 0457), on both engines. Of 43 maps with a 3D skybox read then, only gm_construct_renovation and
  gm_brmovie_complete also lay in their room's shadow, in part (rays to the sun from the spawn points).

**Rooms that lightmaps lit by bounce are black** (CF, 2026-11-10)
- A spawn hall, a stairwell and a tower had no fixture at all. Give them fittings with visible emissive panels, and
  check each generated light with a trace in game: a ceiling that is a brush entity is not among the world's faces, so
  one room's panels hung 6 units above it.

**A lawn seen towards the sun turns dusty grey** (CF, gm_flatgrass, 2026-11-10)
- At roughness 0.60-0.88 a large lawn at a grazing angle reflects the sky and the sun's broad lobe. The opaque
  material has no specular weight: raise the lawn's roughness to 0.88-1.0.

**Keep map textures at 8K or less** (CF, 2026-11-09)
- The runtime's staging buffer is 96 MB. A 16384 px BC7 albedo (341 MB) logs "doesn't fit into STAGING memory", uploads
  synchronously and stays resident whole, about 1 GB for one material. Set the period with the UVs instead
  (`$basetexturetransform`, which Remix honours).

**A copied tree card draws as a white square** (CF, 2026-11-10)
- `$alphatest` and `$translucent` are bits of a material's `$flags` (1 << 8 and 1 << 21): `Material:GetInt("$alphatest")`
  answers 0. Read `$flags` before copying a material with `CreateMaterial`.

**A session that waits forever** (CF, 2026-11-09)
- With the game menu or the console open single player pauses: `CurTime()` stops, and so do timers and
  `rtx_agent_frames`. Hiding the menu did not resume it: quit and start again.

## Skinned models and engine settings

**R3-016: limbs, clothes and hair in bind pose around the pelvis** (MH, found by the user, fixed 2026-10-29)
- Symptom: on modern_house, new HSR characters, their ragdolls, the player model and the hands were drawn
  with every limb at the pelvis; Model Hotloader's models and models with a `.sw.vtx` looked right.
- Cause: the remaster scoped `r_forcehwlight 1`. The RTX fixes then light every model on the GPU, and with
  `r_forcehwskin 0` Source skins a model without a `.sw.vtx` through its fixed-function hardware path,
  which never sets `D3DRS_VERTEXBLEND`, indexed blending or `WORLDMATRIX(1+)`. Remix reads that as "not
  skinned" and draws the mesh rigid on its first bone. The classic install never had it on: its launch
  option `+r_forcehwlight 1` runs before the variable exists.
- Fix: Modern House no longer sets it (fork `claude/modern-house-rtx` `e96ad7f`; item 3829275998 updated to
  `0.0.0-dev.202610300425+d7efd636`); the user confirmed the models in game. `mat_softwareskin 1` would
  cover it, but it is a cheat variable that Source resets when `sv_cheats` goes back to 0. Rule: no add-on
  forces `r_forcehwlight 1` (this repository's QoL handover, R3 triage, RESEARCH.md section 32).
- The Backrooms add-on stopped setting it too (`98d7682`, 2026-11-01), and the RTX package's render guard now holds
  `r_forcehwlight` at 0 whatever Lua asks for. Backrooms had measured a cost of turning it off: 34.7 to 62 ms a frame
  in a whole-map state on gm_br_complex (2026-10-27, before the `r_novis` fix). The Modern House branch still carries
  an old copy of `br_rtx.lua` with the line: do not copy it into a new map.

**`r_forcehwskin 1` draws player and NPC models as flexed faces without bodies** (BR, 2026-10-27)
- gmRTX persists `r_forcehwskin` in GMod's `cl.db` cookie table and applies it at startup; a test left it at
  1 and the row had to be removed. Don't set it.

**Calling gmRTX's model reload mid-game crashes** (BR, 2026-10-27)
- `RTX_ReloadModelsAfterHardwareSkinningSettings()` crashed GMod twice in the MDLCache flush; gmRTX calls it only during
  a load. Don't call it from a test. Since the review of 2026-11-16 it refuses, and returns `false`, unless rendering is
  single-threaded, and works at most twice per client Lua state.

**`sv_cheats 0` changes the session** (BR, 2026-10-27)
- It resets every cheat variable gmRTX's `autoexec.cfg` set (`r_novis`, `mat_softwareskin 1`, `mat_frame_sync_enable 0`,
  `mat_fastnobump 1`, `r_unloadlightmaps 1`, ...). Backrooms' first stock figure (128 ms) and its fast "first session"
  came from one.
- GMod's New Game screen does exactly this, so a player's session runs with those defaults, and one started with `+map`
  or the console's `map` with the package's values (ADR 0401). Say which start a number comes from: on a map of
  thousands of props they differ by half.

**Archived convars keep their saved value** (MH and BR, 2026-10-27/28)
- An archived client convar is written to `cfg/client.vdf` even at its default, so changing the default never
  reaches an install where it was saved (`mhrtx_pvs` and `brrtx_pvs` defaulted to 1). Rename the convar
  (`mhrtx_cull_pvs`, `brrtx_vis`).

## Visibility and frame time

**The RTX fixes' map reader refuses the map: every light on, no cluster** (BM, 2026-12-23)
- Symptom: `[gmRTX] The RTX fixes' map reader could not read maps/<map>.bsp: edge vertex index`, then "their map features are
  off"; `RTXMap.Ready()` is false, so an add-on that asks `RTXMap.Cluster` keeps all its lights on (3,320 of 3,340).
- Cause: 12 of the map's 107,878 edges name the vertex 65535, leftovers of the map compiler that no face uses; the reader
  checks every edge.
- Fix in the remaster: the add-on walks the BSP tree itself (planes, nodes and leaves read once as strings, 2.2 MB; a node
  decoded when first met): 60 lookups with the file read in 1.2 ms, 484 points equal to an offline walk
  (`cl_main.lua`, `clusterFromTree`). The visibility lump's second row per cluster gives the PAS the same way. Grep a new
  map's first console log for "could not read".
- The reader takes such maps from the RTX package with ADR 0512 on (proposed 2026-12-31; look for it in the changelog of the
  package the players have). They come from VBSP++ (worldspawn's `bsp_compiler`) with an empty original-face lump, as GM and
  Site 19 (beta, gamma) do. An add-on that must also run on an older package still needs a way of its own. With that package
  Light2RTX also finds these maps' lamps without NikNaks (BM: 3,308), so `rtx_api_map_lights_autospawn 0` matters there too.

**Rooms next door vanished from the ray-traced scene** (MH 2026-10-27, BR 2026-10-28; the user's report)
- Symptom: the user, playing with DLSS and frame generation at about 200 fps, found "the culling is too
  aggressive and when entered a room, the room next to it are hidden". Reflections, shadows and bounce from
  neighbouring rooms were missing.
- Cause: the client drew only the engine's PVS (the remaster had turned it back on), lights were switched by
  distance, and the server sent only entities in the player's PVS (a fifth of modern_house; on Backrooms the
  PVS is about 1 % of the map).
- Fix: MH draws everything, keeps all 341 lights on, and adds 31 PVS-cover points to every player's PVS on
  the server (16.6 ms against 17.1 ms, within the noise). BR widens every PVS lookup to the PAS
  (`rtx_patch_vis_pas`, 2-5 % of the map; 13.2 against 13.6 ms) and switches its lights by PAS with no
  distance limit. The user confirmed both, with no performance change.

**The PAS on the public branch's engine culls too much** (CC, CR, 2026-12-11; the user's report)
- Symptom: in the user's game on Garry's Mod's default branch, gm_concretecity under `cctrtx_vis pas` missed ground
  beneath trees that still drew.
- Cause: not looked for. `rtx_patch_vis_pas` was only ever checked on the x86-64 branch's engine; the default, prerelease
  and dev branches run another build.
- Since then the add-ons of CC, CR, TH, FA and OD take `pas` as the whole map where the game is `gmod_win64.exe` at the
  root (`MAIN_ENGINE` in the autorun). The add-ons before them that default to `pas` (BR, BM, CF, AG, OF, ST, MP, FK, BO,
  AH) still use the patch there. With the whole map drawn, the 3D skybox room shows as world geometry again: hide its
  props, or use `pvs` where the map allows it. (Not needed since the package of 2026-12-22, which leaves the room out.)
- BM compared the two on the public build (2026-12-23, 20 cameras, 1080p): `pas` 5.2-9.4 ms a frame, `all` 23.6-31.2, no
  surface missing, and `all` showed other places of the map standing over the parking lot; it ships `pas`. The one
  difference was a blended ground's texture ("One of two blended textures"). Compare pictures per map before choosing.

**Every camera 30-40 % slower, the views without the change too** (L3, 2026-11-09)
- A game was running on the same GPU (`nvidia-smi` listed it). A uniform slowdown across unrelated views is outside
  load, not the change. Check the GPU's process list before timing and, when something else runs, compare stock and
  remaster back to back in one session and report ratios. Other programs never block or delay a test (the user,
  2026-11-09: they may be streaming or other sessions' shared compute): launch anyway and note the skewed timings.

**Nothing to cull on an open map** (L3, 2026-11-08)
- lestnicha3's visibility data lets 93 of its 94 clusters see each other: PVS culling would win nothing,
  and the path tracer needs the whole island anyway. Measure the PVS before writing culling.

**Fresh sessions ran Backrooms at 41-48 ms instead of 13 ms** (BR, 2026-10-27)
- Cause: gmRTX turns the PVS off twice, `autoexec.cfg`'s `r_novis 1` and the `rtx_patch_forcenovis` patch;
  the addon turned off only the patch. The first session was fast only because `sv_cheats 0` had reset
  `r_novis`.
- Fix: scope `r_novis 0` as well. After changing it, the camera must move to another vis cluster before the
  engine recomputes the visible set (46.8 ms with the camera still, 12.8 ms after moving). Ruled out on the
  way: Lua, focus, frame generation, CPU-die affinity, the light updater, opacity micromaps, replacement
  materials, junction against real folders.

**The whole map is CPU-bound on big maps** (BR, 2026-10-27)
- About 46 ms a frame with 5000-9000 model renders: about 40 % Source model rendering, 30 % Remix per-draw
  preparation (12 % one global lock in every `RtxOption` read), 11 % one `ReadProcessMemory` per model render
  in RTXFixesBinary's `R_StudioRenderFinal` hook. Fixed in the hook (`62f4af0`, 46.4 → 44.6 ms) and in the
  runtime (lock-free option reads, build `A8E39D93`, 44.0 → 35.5 ms). Still too slow to draw these maps whole.

**Low GPU use, three game threads pegged, 22 fps on modern_house** (MH, 2026-10-27)
- Cause: the user had moved add-ons out to load faster, `modern_house_rtx` among them; the Remix mod still
  loaded, but gmRTX's light updater drew a helper model at each of 1069 map lights every frame.
- Measured: 45 ms and GPU 35-40 % with the updater, 19.6 ms and GPU 87 % with its three hooks paused.
- Fix: the addon back. Ship and install both halves; check for the addon's `created` line. Low GPU use with
  pegged game threads: suspect the light updater first.

**gmRTX's own map lights doubled the remaster's** (BR, 2026-10-27)
- Light2RTX made 1255 and 2278 always-on API lights on top of the remaster's. Flipping `rtx_lightupdater`
  instead ran Light2RTX over the whole map (seconds of hull traces) and set `rtx.skyBrightness` 0.0424.
- Fix: scope `rtx_api_map_lights_autospawn 0`, clear what Light2RTX made, suspend the updater's three hooks
  while the map runs, and never change the user's archived `rtx_lightupdater`.

**Distance-switched lights saved nothing and darkened far rooms** (MH, 2026-10-27)
- 341 lights on against the 30-300 a distance manager kept: no measurable difference at 4K (an earlier
  3-5 ms estimate did not reproduce); at night the far rooms looked dark from the lawn.
- OF (2026-11-20), a distance limit on top of the PAS (`ofrtx_light_range`): at 1200 units the break room
  went from 117 lights to 24 and gained 0.5 ms, the other slow views 0.0-0.4 ms. The cost is in having API
  lights at all: all of them off saved 2.7-3.2 ms with about 100 on, and a scene with a single API light
  already pays about 1.3 ms at 4K; each further light costs little. The limit stays in the add-on at 0 (off).

**Overlay FPS is four times the engine rate** (MH, 2026-10-27)
- The user's overlay includes DLSS 4x frame generation; divide by 4, or measure engine frames
  (`rtx_agent_frames`).

**Measurements spoiled by other work** (MH, 2026-10-27)
- A concurrent NVTT encode put stock modern_house at 90+ ms (37.2 ms idle) and the first load at 389 s
  (150 s clean). A mod hot reload is followed by seconds of texture streaming (18 fps against 12.7 ms on BR).
  GMod clamps `FrameTime()` at 100 ms (BR's stock runs): count frames by wall clock.

**gmRTX's light updater on a map full of light entities** (ST, 2026-11-20)
- The RTX guard line named it: `RTXReady_RenderLightUpdaters` 38-42 ms of every frame (worst 360 ms) with
  2189 light entities, and most of the station still dark. Stock ran at about 150 ms a frame by wall clock
  (GMod clamps `FrameTime()` at 100 ms, so `rtx_agent` read 100.0 everywhere); the remaster, with the updater
  suspended, its own 2253 API lights and the PAS drawn, at 25 ms (19.6 ms median of 32 cameras by engine
  frames).
- The number of API lights cost little here too: at the core, 645 lights against 129 or 47 timed 32.0, 31.1
  and 31.6 ms (`strtx_light_range`), so no distance limit by default.

**Skybox brushes hide what the PAS leaves out** (ST)
- From an outer catwalk camera a whole wall of the station vanished with `strtx_vis pas`; no face ahead was in
  the camera cluster's PVS. 41 % of the map's brush area is `toolsskybox`: vvis treats those brushes as solid,
  the game draws sky there, but Remix's sky does not occlude, so the whole map drawn shows what the mapper
  hid. The PAS matches the original game and costs a third (the whole map: about 47 ms).

**What the remaster's frame time buys** (AH, 2026-12-01, RTX 5090, 4K)
- Stock 12.9 ms, the remaster 15.8 ms. Its 39 API lights cost about 2.5 ms, and a light range leaving 20-29 of them
  on saved 0-1 ms: Remix's cost of local lights does not follow their number, so a range is not worth its risk on a
  small map. Clear glass 0.4-1.5 ms where windows fill the view (the add-on's `ahrtx_window_glass 0` leaves the panes
  out for players who want the frame). The PAS against the whole map, the haze and parallax: nothing measurable.
  Parallax at displace_in 0.0004-0.0006 (plaster, wallpaper) is invisible anyway: `height` 0 for them in
  `overrides.json`.

**What the remaster's frame time buys on a mall of 42 stores** (GM, 2026-12-02, RTX 5090, 4K)
- The map is heavy for the path tracer in stock and remastered alike (the GPU at 93 %, 40-85 ms a frame): on twelve
  views the remaster's median was 59 ms against stock's 58 (stock with the remaster's PAS visibility, since the RTX
  package's whole-map drawing had ended a stock session). Measured one at a time: the 2,601 lights nothing measurable,
  the glass 0-2 ms, the haze nothing, `ggrtx_vis pvs` 4-7 ms less; the whole map drawn put two views past 100 ms.
- Frames at the engine's 100 ms cap struck stock and remaster runs alike, a different view each run (the first visit
  of a packaged texture set, the server's props near a placed player): run each side two or three times and take
  each view's median without the capped frames; a single run made two remaster views look 2.5 times slower.

**Thousands of static props: the frame is the CPU's, culling on by default** (FA, 2026-12-16, RTX 5090, 4K)
- gm_frutiger_aero ran at 5.5-6 fps (170-176 ms) in stock RTX and the remaster alike, the GPU a quarter busy and the
  game on about four cores; gm_construct in the same session 74 fps. The RTX package draws every prop every frame (it
  switches the engine's and the client's frustum culling off) and the map has 3,738 static props of 770 models and 320
  dynamic ones. In stock RTX: the static props off 45 ms, every entity off 14 ms, the world's 15,352 brush faces off no
  change; the remaster with its dynamic models hidden 10 ms less. The add-on's `*_cull 1` (props drawn only in view,
  Remix's object anti-culling keeping static ones once seen) gave 25 ms in the atrium and 54 ms on the open sky deck.
  On eight cameras, the package alone: the remaster with culling 42.8 ms median (21-103 ms), stock RTX 177 ms. The price: a prop not yet seen casts no shadow, and Remix drops a kept prop that lies in the view while the engine does not draw it (the PAS's far props), so after a teleport a palm overhead can lose its shadow until it is in view again.
- Count a map's static props (the BSP's static prop lump) before choosing the default: a few hundred cost nothing
  measurable (gm_construct_renovation's 367), thousands decide the frame (Frutiger Aero's 3,738; Garry's Mall 2 has
  6,050): `*_cull` on for those.
- These figures are from before ADR 0401 (published later that day), which made each prop cheaper: this map without
  culling went from 198 to 72 ms in a console start and from 109-117 to 36-42 ms in a menu start. Measure again before
  you choose the default for another map.
- "A flat 100 ms" is the engine's clamp, not a measurement: `RealFrameTime()`, and so `rtx_agent_frames`, never reports
  more, so three sessions read 100.0 ms at every camera while the game ran at 4-6 fps. Count frames against `SysTime()`
  in `PostRender` (`perf.py`'s `wall_fps`). Not the cause, each ruled out in one session: DLSS frame generation (the
  PoC's `user.conf` has it on; off for the session it changed nothing), the hidden desktop, the RTX package's
  map-start texture scan (`RemixCategoryManager_WorldScan`, 28 ms a frame while it runs, then done).

**Lights only at night where the sun lights the room** (VP, 2026-12-06, RTX 5090, 4K)
- The pool hall's 18 day lights cost 2.1-2.8 ms indoors and 1.2 ms on the lot: as on Atmospheric House, Remix's cost
  of local lights hardly follows their number (11 ceiling panels about 1 ms, 7 dim pool lamps nothing on top). By day
  the sun through the roof lit the hall, and shots with and without the lights could not be told apart (the panels'
  lenses glow as emissive surfaces either way): every light became a night light, and the remaster measured 17.4 ms
  by day against stock's 16.6, 22.8 at night in the hall.
- On a map this small the whole map, the camera's PAS and its PVS measured within 0.4 ms (1.8 ms on the lot, inside the
  spread), and props culled to the view gained nothing: leave the RTX package's whole-map drawing.
- The first frame-time pass after a fresh package deploy put two outdoor views 5 ms high (22 against 19 ms); an A/B pass
  right after measured them at stock plus 2.5. Take timings from a second pass.

**What a map's lights cost, measured in one launch** (AM, AA, 2026-12-06, RTX 5090, 4K)
- The mall's 12 inset lights cost 1.1-1.2 ms and the remaster ran faster than stock (21.3 against 22.8 ms). The
  apartment's lights cost 2.5-3.2 ms on every view, switched off and on three times in a row (`<prefix>_lights 0|1`).
  Merging identical lights (57 to 38), no volumetric part and lighting only the camera's PAS or PVS left that as it was;
  the first N lights in the kitchen cost 0.6 ms for one, 1.3 for 4, 1.5 for 12 and 2.8 for 38. The rooms need them by
  day (stock RTX leaves the bathroom black): kept, the cost stated in the docs.
- Separate frame-time passes of the same build spread by 0.6 ms: a change smaller than that shows only in an A/B that
  alternates inside one launch.
- A light-subset test that keeps the original list in a table of its own (`lightsSaved`) survives the add-on's reload
  and brings the old lights back when it restores: clear the table before trusting a later measurement.

**Night-only lights again, and Source's fill lights** (CA, 2026-12-06, RTX 5090, 4K)
- The mapper put dim point lights (brightness 10-15, 14 in all) under most of the 12 ceiling spots: fills standing in
  for the bounce light Source could not compute. Under path tracing they only add light count: `points.min_brightness`
  40 leaves them out (27 entities, 13 lights).
- The loft's big windows light it by day: the 13 lights cost 1.7-1.9 ms and shots with and without them could hardly be
  told apart, so every light became a night light (`gen_lights.py`'s `all_night`), as on Vacation Pool.

**A map of rooms in one void: every light on, and a range limit that changes nothing** (FX, 2026-12-08, RTX 5090, 4K)
- gm_flux2's rooms float in one open void, so the camera's PAS holds the whole map and all 475 API lights stayed on in
  every room. They cost about 2 ms (on and off three times on four rooms); a 2500-unit light range left the frame
  within 0.1 ms, as the light counts on Atmospheric Apartment did: Remix's cost of local lights hardly follows their
  number. The lights stayed (stock RTX leaves several rooms black); the package measured 15.4 ms against stock's 13.2.

**No cluster without NikNaks: every light on, one exposure everywhere** (OD, 2026-12-16)
- The add-ons asked NikNaks for the camera's visibility cluster. The RTX package stopped carrying it on 2026-12-11 (its
  licence, ADR 0389): for a player without their own copy the light manager and the exposure by place find no cluster.
- The RTX fixes' own interface answers instead: `RTXMap.Ready()`, `RTXMap.Cluster(pos)`, `RTXMap.Visible(pos)` (ADR 0390;
  the PVS, not the PAS). OMV Dijiang's `cl_main.lua` uses it (`VisibleSet`, `CameraCluster`), with lights within 900 units
  (`pvsNear`) kept on whatever the PVS says. The other maps' add-ons still ask NikNaks only.

**Lights that follow the map's switches** (GA, 2026-12-09)
- The add-on's client switched a group by `GetGlobal2Bool("<prefix>_on_<group>")`, but no server code in the
  Garry's Mall 2 lineage set it, so a room's switch changed nothing. The server now follows every named light entity
  (`AcceptInput`: TurnOn, TurnOff, Toggle) and publishes per name once a tick. A `Toggle` reaches each entity of the
  name, so the state is kept per entity (a group-wide flip toggled 36 times and ended where it began). Test it from
  the server: `Fire("Press")` on the `func_button` nearest the switch, then read the global and the active light count.
- With the geometry mode drawing the whole map ("all"), the lights followed it and all 267 stayed on wherever the
  camera was. In a map of separate places (three apartments and a garage) the lights follow the camera's PAS anyway.
- In an open-plan floor two light groups can disagree with the original in opposite ways (the kitchen 0.5 EV bright,
  the living room 0.4 EV dark): no room exposure fixes that. Scale the groups' boxes in `lights_style.json` "regions",
  then calibrate again.

**One-colour materials merged into atlases for the vanilla game** (FA, 2026-12-19)
- What was slow (`+showbudget`, the author's performance build with its props already grouped, 1080p with 4x MSAA):
  Static Prop Rendering about 11 ms at the garden, Other Model Rendering 3.5 ms, World Rendering 1 ms. Source draws a
  static prop mesh by mesh and batches world faces by material, and VBSP makes one material per base and cubemap: 585
  brush materials from 28 bases.
- Fix: materials whose base texture is one colour (or within 1.2 levels of one) and whose VMT settings match apart from
  the envmap tint join an atlas of 16-texel cells (BGRA8888, one mip, NOMIP and NOLOD), the tint per cell in an
  `$envmapmask` (RGB, `$envmaptint` the group's largest). Brushes: each texinfo's texdata points at the atlas and its
  texture vectors shrink so its faces' UVs stay within +-0.26 of a cell's middle (lightmap vectors untouched, so the
  baked lighting stays), one patch per cubemap. Models: recompiled from their SMDs with studiomdl (an unchanged recompile
  gave the shipped MDL, VVD, VTX and PHY byte for byte), merged triangles' UVs squashed into their cell
  (`0.5 + 0.26 tanh(uv - 0.5)`), sequence-only SMDs too (studiomdl lists their materials in the texture table, and the
  engine loads them); each static prop's `sp_N.vhv` and `sp_hdr_N.vhv` rewritten in the new hardware vertex order, a
  vertex taking the colour of the old one with the same position and normal in the same LOD (none unmatched).
- Result: brush materials 585 to 361, 518 models rebuilt; vanilla median frame time -8.7 % over 18 cameras (-1.7 to
  -21 %, two alternated runs per build), VProf a frame: static props about -0.7 ms, animated models -0.6 ms, world -0.3
  to -0.45 ms; stills the same but for moving things. Few static-prop mesh sections were flat (884 of 7,196): the gain
  is mostly the world's batches and fewer material switches.

## Loading

**Hang at "Collecting materials for Lua fixers"** (BR, 2026-10-27)
- gmRTX's material collector built every mesh of every static-prop instance (`NikNaks.ModelMaterials` →
  `util.GetModelMeshes`). Fixed in gmRTX Lua (`672ada9`): each model's materials read once from its `.mdl`
  header.

**Fatal "Too many verts for a dynamic vertex buffer (57466>32768)"** (BR, 2026-10-27)
- gm_br_pitfalls' `cden_containerset.mdl` group took Source's software path, which rebuilds it in a
  32768-vertex buffer. Wrong guesses first: PVS on, `r_drawbatchdecals 0`, `r_forcehwlight 1`. Found from a
  crash dump and disassembly; fixed in RTXFixesBinary (groups of 32768 vertices or more drawn on the hardware
  path).

**First-frame freeze from the `.sw.vtx` probe** (BR, 2026-10-27)
- RTXFixesBinary looked for a matching `.sw.vtx` on every GAME search path (about 800) per model. Fixed: a
  miss on the GAME-wide lookup ends the search, and misses are cached per map (442 models on pitfalls,
  `6b4794f`). The "30 s" theory was wrong: 1.4 s per load.

**A debug view built its meshes on every load** (MH, 2026-10-27)
- gmRTX's skybox boundary renderer, off by default, walked every BSP leaf in a coroutine for 60-90 s at 3 ms a
  frame. Fixed in gmRTX (`de3bfbd`): built only when switched on.

**Where the rest of the load goes** (MH, 2026-10-27)
- About 35 s of client Lua start-up for the user's ~250 add-ons, the 136 MB BSP (126 MB lightmaps), and gmRTX's two
  model reloads. Not the map's addon. The remaster cannot change the map file. Since ADRs 0238 and 0239 (2026-11-16) the
  user's game loads this map in 30 s instead of 92.

**`map` sent while the Workshop was still mounting** (PR, 2026-10-26)
- A first partial line ("Mounted 19 of 765") matched too early; the map then failed or the window stopped
  answering. Wait for the full mount (90 % or the second mount line) and a quiet log.

## Materials and USD

**One of two blended textures, by the drawing mode** (BM, 2026-12-23)
- A WorldVertexTransition strip (rock_015 with moss_003 over it) was bare rock under `pas` and `pvs` and all grass under
  `all`: Remix keeps one texture of the draw, and which one changes with the mode. Where both textures serve only that
  material, `gen_blend.py` bakes the pair through tileable noise at the original's share and gives it to both hashes.

**A self-shadowed bump map read as a normal map** (BM, 2026-12-23)
- `$bumpmap` with `$ssbump 1` (names in `_ssbump`, `_ssb`) stores the light along Source's three bump basis vectors, not a
  normal. Read as one, every ceiling tile leaned to one side, in November's build too. `compose.py` decodes it through
  the basis.

**A painted wash near black: make it a decal** (BM, 2026-12-23)
- A mural whose texture is a soft white wash (`$translucent`, alpha 0.35-0.55) on a brush in front of the wallpaper came out
  near black where it is half transparent. With its hash in the static decal category (`RemixMaterial`, `hashes.decal` in
  `sh_config.lua`) it is blended onto the wall behind and lit with it.
- A category given while the map starts is lost in the renderer within a minute, while `GetHashCategory` still answers it: the
  package alone showed the dark mural that the development session, reloaded several times, had right. Take it away and
  give it again some seconds after the start and every 30 seconds (`M.decalRuns`).

**Opaque materials named like glass made glass** (AG, found by the user, 2026-11-19)
- Symptom: the glass railings' handrails, posts and clamps were clear glass (the user named the hash,
  `62509E09427E88CC`); so were the tower's exterior mullions, an office window's frame and an HL2 door's
  frame, and closed blinds became plain frosted glass.
- Cause: the class rules matched `glass` and `window` in the names (`railingglass`, `unique/window`,
  `doorglassmain`, `glass/blinds_illuminated`). The VMTs say otherwise: opaque `VertexLitGeneric` phong
  metal or a self-illuminated `LightmappedGeneric`, no `$translucent` or `$alphatest`, DXT1 without alpha.
  The models carry no pane at all (`mdlgeo.py`: railing_glass's largest triangle is 49 units^2, a strip of
  the handrail tube; the panes are separate `glass01` brushes).
- Fix: before a texture gets a translucent material, check its VMT (`$translucent`, `$alphatest`, the
  texture's alpha) and, for a model, where its UVs and big flat triangles fall. Pin the false ones before
  the glass rule (metal, painted metal, fabric with its self-illumination as emission).

**Mirror-smooth opaque glass: ripples, then specks** (AG, 2026-11-19)
- Symptom: the tower's opaque exterior windows (the offices drawn in, `facade_glass`) reflected the city
  rippled, and at roughness 0.02-0.03 the far city in them had amber and white specks: the clouds broken up.
- Cause: PBRify's normal of the painted desks behind the glass tilted it up to 4 degrees (99th percentile,
  16 at most); a mirror doubles any tilt. Below about 0.03 the runtime treats a surface as a perfect mirror
  (primary surface replacement), and that path shaded the far, true-scale city in it with specks. Ruled
  out, with measurements: holes (the specks did not match the scene behind the hidden pane), gmRTX's
  DECAL_STATIC flag on world textures (cleared every frame: no change), the alpha (255 everywhere).
- Fix: no normal map where a recipe adds no relief (`compose.py` writes none when all slopes are zero) and
  an even roughness of 0.035; 0.045 and up blur the reflection like frosted glass.

**Frosted bands and wired glass on clear glass** (AG, 2026-11-19)
- A plain thin-walled translucent material loses what the original's alpha drew on its glass: the office
  partitions' two frosted safety bands (alpha 0.70 over 0.32), the wire mesh of wired safety glass.
- Fix: the translucent material's diffuse layer. `use_diffuse_layer = 1` turns `transmittance_texture`
  into a diffuse coat (RGB its colour, alpha its coverage), and `enable_transmission_mask = 1` lets it
  shadow the light through the pane. Redraw the original's alpha as a crisp mask (`glass_layers.py`).

**Texture names with backslashes** (AG, 2026-11-18)
- CS:GO's model materials reach the inventory as `models\agency\...`; the class rules written with slashes
  missed them. Normalise to forward slashes before matching.

**Five textures predicted wrong** (MH, 2026-10-27)
- 106 of 110 predictions matched; HL2's `lights/white*` and two de_elysion metals are uploaded from other
  mounted copies. Fixed with `live_hashes.py` merged by `tex_jobs.py`.

**Props drawn at a smaller mip than the file's: the VTF's LOD clamp** (HP, ST; every remaster scanned 2026-11-26)
- Symptom: a prop's replacement never shows, though its prediction matches the file: Half-Life 2's AR2
  ammunition crate and Magnusson device (HP); on ST the backstage light panel
  (`models/props_lights/light_panel_glass_backstage1`; not checked in game).
- Cause: the VTF's LOD control resource (`LOD`, VTF 7.3+) clamps the size the game loads at `mat_picmip 0`. The
  game uploads that mip (the light panel: 1024 px in the file, 512 drawn) and Remix hashes it, while
  `tex_jobs.py` hashed the file's top mip only.
- Counts, textures in `work/textures.json` clamped below their file's size (replaced): AG 0 of 219 (one `LOD`
  resource, no clamp), OF 0 of 340 (two, no clamp), ST 6 of 426 (6), MP 1 of 299 (1), FK 4 of 539 (4), BO 8 of
  670 (7; an animated screen is left to the game), HP 2 of 74 (2). Every live hash read for one of them (20
  textures, the screen's five frames among them) was the clamped mip's. The maps' live hashes had covered 17 of
  their 18 replacements; the one left is ST's light panel, whose material no live read reached. Not rebuilt (the
  user, 2026-11-26). MH, BR, L3 and BM were not scanned: no work folder of theirs is left.
- Fix: `tex_jobs.py`'s `lod_skip` (HP's tools, the first to have it, and every pipeline since) adds the clamped mip's
  hash of every frame beside the top mip's; port it into a copy of an older one. And list the replaced textures that no
  live hash confirmed (`remix-hashes-and-layers.md`, "Checking that the replacements apply").

**The mirrors grey, 42 textures unchanged though composed: gmRTX's solid-colour fix** (BM, 2026-11-09)
- Symptom: the store's mirrors (a 16 px grey texture) kept their grey; the blue hotel wall, car paint and
  chrome, the frosted glass and a few signs kept the game's look. `RemixMaterial.GetAllTextureHashes`
  returned hashes no prediction had, and `Material(...):GetTexture("$basetexture")` named
  `rtx_solidcolor_<material>_rt`.
- Cause: gmRTX's `cl_fix_solid_color_materials.lua` (`rtx_fixsolidcolor_enabled 1`) gives every material
  whose base texture is a solid colour its own render target (the colour, two pixels toggled by a hash of
  the material name) so that Remix can tell such materials apart. The hash Remix sees is that target's, one
  per material: every cubemap-patched copy (`maps/<map>/..._x_y_z`) has its own.
- Fix then: the live hashes. Draw the whole map (`bmrtx_vis all`), move the *player* through every region (the
  server sends entities by the player's PVS, not the held camera's), run `live_hashes.py`, then `tex_jobs.py`
  (merges them) and `compose.py` (it refreshes the hashes in `composed.json`) and `build_mod.py`.
- Not for a new map: the hash of such a target changes with the game's build and the RTX package, so those
  replacements stop applying (VP's roof, FX's "Every flat colour moves"). Give the materials their own textures back
  (`gen_maptex.py`, `mapTextures`) and key the replacement to the file's hash.

**Tag textures lose their hash at a lower Texture Detail** (PR, RTX Water, 2026-12-18; a player's report)
- Symptom: grey, noisy water on gm_poolrooms in a player's game, clear water in the tests.
- Cause: at Texture Detail Medium or Low (`mat_picmip` 1 or 2) the game leaves out the top mips of every VTF without the
  flag `TEXTUREFLAGS_NOLOD` (0x200). The tags came up at half their size, under hashes no replacement knows.
- Fix: write tags with the flag (0x2200 with the alpha flag); pixels and hash stay the same (ADR 0426). RTX starts now
  raise the setting to High for the session (ADR 0425). The map pipelines' `vtfwrite.py` writes 0x2000 unless told
  otherwise (2026-12-21): pass `flags=FLAG_EIGHTBITALPHA | FLAG_NOLOD`.

**Old mods never applied** (the blood mods, 2026-10-27)
- Keyed to the other texture-hash scheme; and where they would have matched, the normal and roughness maps
  were swapped and blood was 97 % metallic. Read the hashes back from the game, and check what each map in a
  mod is, before trusting an existing mod.

**Every texel transparent** (rainbow blood, 2026-10-27)
- `int inputs:alpha_test_type = 0` is "never". Leave it out.

**A colour constant did nothing** (MH, 2026-10-27)
- Mirrors and LED strips kept the game texture: an unauthored `diffuse_texture` inherits it. Author it
  empty (`@@`).

**Glow colours warmer than intended, the whole map's balance off** (PR, 2026-10-26)
- Colour constants are decoded as sRGB, and the linear kelvin colours were passed as if sRGB. Large emitters
  light the room through GI, so their colour sets the white balance as much as the lights. Pass sRGB values;
  a bound emissive texture overrides the colour constant.

**Material tints are applied live: baking them tints twice** (L3, verified 2026-11-08; MH bakes them)
- gmRTX's fixed-function shaders pass a material's `$color`/`$color2` as `D3DRS_TEXTUREFACTOR`. Remix
  applies that factor only to textures in the decal, particle or allowBakedLighting categories, and gmRTX's
  smart-mark puts every world texture and every BSP static-prop material in DECAL_STATIC (0x1000). So the
  tint reaches the replacement albedo live (the albedo debug view, index 23, shows it; index 32 is the raw
  albedo). lestnicha3's pavers (`$color2` 0.51) came out right only with the tint left out of the bake.
- Modern House multiplies tints into its composed albedo (the near-black slatted wood, the 51 % grey gloss
  panels), so on its DECAL_STATIC textures they apply twice. A new map: don't bake tints; compare views 23
  and 32 on a tinted surface first.

**An edging near black** (L3, 2026-11-08)
- `$color2` 1.59 on the arches' and rims' edging overflowed through the texture factor to near black.
- Fix: the addon takes that one texture out of DECAL_STATIC (`RemixMaterial` category remove, then set, after gmRTX's
  smart-mark has run: it marks 3 s after load, 5 s then, and again for pending textures, so recheck on a timer for a
  minute), and `compose.py` bakes the brightening (`bake_tint`). Don't edit the material's `$color2` live instead: a
  `Material:SetVector` right after a camera cut lost the device (`VK_ERROR_DEVICE_LOST`, 2026-11-08).

**The concrete's grain was gone** (L3, 2026-11-08)
- Source draws `$detail` as a second fixed-function pass, and gmRTX marks the detail texture decal plus
  ignore (0x1008), so Remix shows the bare base. Bake it into the base before the AI stage: mod2x,
  `base * lerp(1, 2 * detail, $detailblendfactor)` in gamma space, the gain normalised to a mean of 1, a
  whole number of repeats on tiling textures (`detail_bake.py`).

**Halftone blobs after the upscale** (L3, 2026-11-08)
- The walkways' pavers had a strong detail grain (`$detailblendfactor` 0.76) over a speckled base; the
  DAT upscaler turned the baked grain into black-and-white blobs. Weaker grains (0.56) came out fine.
- Fix: upscale the plain base (`tex_jobs.py` override `detail_bake: false`) and add the grain after the AI
  stage from a CC0 photoscan at full resolution (`compose.py` `micro` with an albedo share). Crop the same
  spot from source, bake, AI output and final before trusting an upscale.

**The walkway floor blurry, joints soft** (L3, 2026-11-08; the user's screenshot)
- Sampler-feedback streaming left the pavers at a tiny mip at a distance. `preload_textures = 1` for this
  0.6 GB mod fixed it; stream only mods of several GB.

**Overlays, detail sprites and the sky missing from the inventory** (L3, 2026-11-08)
- Overlays are not faces: they are BSP lump 45 (`doverlay_t`, 352 bytes, up to 64 faces each). The
  worldspawn's `detailmaterial`, the `skyname` faces and particle materials are not faces either. Add them
  (`inventory.py` reads lump 45 and an `EXTRA_MATERIALS` list).

**"Lump 0 is LZMA compressed"** (L3, 2026-11-08)
- A map repacked with `bspzip -repack` LZMA-compresses each lump (`LZMA`, actual size, packed size, five
  property bytes) and each game lump on its own (flags bit 0, the packed size in its own header). Python's
  `lzma` reads it as FORMAT_ALONE: properties, a 64-bit size, the stream (`bsp.py` `lzma_lump`).

**A dark band on ribbed ledges** (L3, 2026-11-08)
- The concrete class's high-pass on the normal (2 % of the side) flattened board-formed ribs 120-240 px wide
  at 4096; the ledges read smooth and dark. A per-texture override keeps the broad relief.

**Painted grass and a 512 px meadow** (L3, 2026-11-08/09; the user asked for better plants)
- An upscale gives a painted atlas pixels, not blades. Replace the plants with CC0 photoscanned cards at
  the places the model's UVs expect them (`plant_atlas.py`: measure the cards' UV boxes, cut each scan card
  by its alpha component, trim the scan's stretched padding, re-encode its normal, recompute
  transmission). Replace a low-resolution ground with a CC0 ground scan, divided by the material's live
  tint so the result matches (`compose.py` `scan` with `tint_compensate`).

**A dark navy line along every planter and rim** (L3, 2026-11-09; the user's "Gap" screenshot)
- The edging model laid its 17-unit lips 1-1.6 units above the paver floor and left their inner edges
  open. Source's lightmap lit the floor in that slot like the rest; the path tracer shadows it, and seen at
  an angle the slot reads as a uniform navy line. Traces pass through the model (no collision) and hit the
  floor, which is the clue; a cross-section of model and brush faces (`mdlgeo.py`, `bsp.py`) shows it.
- Fix (`gen_skirts.py`): every open boundary edge of the model's upward-facing triangles (welded by
  position) that floats 0.05-4 units over a world floor face, split into the stretches that do; the addon
  draws one mesh of fillets from those edges down into the floor with the model's own material, in
  `PreDrawTranslucentRenderables`. A vertical wall there, in the shade beside a sunlit floor, still read as
  a dark line: 45-degree fillets catch the sky, their foot extended past both ends so corners meet, UVs
  run down the slope (outward plus down cancel on a 45-degree face).

**Backlit grass a lavender carpet** (L3, 2026-11-09)
- A grey `subsurface_single_scattering_albedo` (0.8) made thin-opaque blades scatter white, so backlit
  grass glowed with the sky's colour; on the darker photoscanned blades it read as lavender. Debug views
  23, 32 and 89 were all fine; `rtx.subsurface.enableThinOpaque False` gave green again. Fix: a green
  scattering albedo (0.45, 0.70, 0.12). Test it live by editing `materials.usda` and touching `mod.usda`.

**Dandelion clocks drawn as paper fans** (L3, 2026-11-09; the user's screenshot)
- A white disc with a seed head on the model's crossed cards looked like folded paper with a dark heart.
  Draw the clock as it is built (`plant_atlas.py`): 130 seeds on a Fibonacci sphere, each a beak from a
  small seed head to a parachute of 18 hairs in a shallow cone, the back half darker, lines supersampled
  3x; about 80 % coverage inside after the alpha test, so it stays see-through, and a wispy rim. Draw the
  stem first and the clock over it, a dome normal for the sphere, near-white transmission.

**Grass sheen bluish; dandelions white discs** (L3, 2026-11-08)
- Foliage at roughness 0.4 mirrored the sky: 0.60-0.88. A white blob in the atlas read as a flat disc:
  fibrous seed hairs, a seed head, a dome normal and near-white transmission (`puffs`). Snap alpha-tested
  foliage to 0 and 255 so opacity micromaps classify it.

**White leaf cards on the mall trees, in stock too** (OF, 2026-11-20)
- Symptom: on `mall_tree_medium01` (L4D2's mall tree, in the courtyard), a few leaf cards near the top
  blown out to pure white (255) when seen from below at a slant, beside green ones of the same material;
  from above and looking up into the sun they are green.
- Not the material: rougher leaves (0.88-0.98), no transmission, the API lights near the tree off and a red
  albedo (they turned pink: the texture is ours, the light about ten times a sunlit wall's) all left them
  white. Not the mesh data: one leaf material (`mall_trees_branches02`, alpha-tested, `$nocull`), unit vertex
  normals that face their triangles. Not baked lighting: the runtime ignores vertex colour unless a texture
  is in `rtx.allowBakedLightingTextures`. Stock GMod RTX shows the same cards white.
- So it is how the runtime draws these two-sided cards; the remaster records it as a known issue. Test a
  suspect artifact in stock before spending on it, and keep the diagnostics short: the red albedo and one
  switch per cause settle it in minutes.

**Snow left by the winter map** (OF, 2026-11-20)
- The summer version of cs_office kept three winter textures: `ground/snow01` on a wall's coping and a
  street edge, and de_vostok's snowed-in electrical boxes on a roof seen from the courtyard. List every
  texture named for snow, ice or frost and look where it is drawn (the faces' positions from the BSP, the
  props from `static_props.json`), from the places players stand.
- A world texture that is only snow takes a CC0 scan of what belongs there (`overrides.json`: the class
  and `"scan": {"name": "Concrete025", "repeats": 2}`). On an atlas, `desnow` in `compose.py` finds the
  snow (bright, nearly grey texels, grown a little over their soft edge) and fills it from the bare surface
  around it, in the colour, the normal and the roughness (a push-pull pyramid fill: seamless over holes of
  any size). A smooth fill is enough for a rooftop prop seen from the street; no OpenAI request.

**A mod that sorts early owns shared props on every map** (OF, 2026-11-20)
- 131 of cmdr_office_summer's 295 hashes are also replaced by the user's other remasters (cs_office's
  props, the landscape paintings, the mall trees, carpets and concrete). `cmdr_...` sorts before `gm_...`,
  `funkis_...` and `valley_...`, so its versions show on those maps too (56 hashes on the Backrooms movie
  map, 37 Funkis, 31 Country Estate, 27 Agency, 26 Valley View Mall), and `bigcity_rtx` wins 10 on the
  office map.
- Before installing next to other remasters, compare not only the hashes but what each replaces them
  with: the 27 shared with gm_csgoagency have the same class, maps and inputs (21 share the very OpenAI
  colour), so Agency's map keeps its look. A shared world texture with a map-specific look (Level 0's damp
  carpet, say) needs a tag texture on its own map instead (`remix-hashes-and-layers.md`).
- Asked whether to keep the office's versions or keep them to the office's map with tag textures, the user
  kept them and set the rule for every package: "keep them, the gma must be standalone". Each package
  carries its own map's textures in full; none is left out because another remaster's item has it.

**One texture under two material names** (OF, 2026-11-20)
- `models/props/cs_office/poster_backing` and `models/props_interiors/poster_backing` are the same image,
  one Remix hash. `build_mod.py` wrote both names' maps though the layer keeps only the first material's
  block, so three DDS files (1.7 MB) went into the package and nothing read them. The build now skips a
  material whose hashes an earlier one took, and `pack_mod.py` stops unless every packed texture is named by
  a layer and every name a layer gives is inside the package (Remix's `AperturePBR_*.mdl` shaders aside).
  Agency's package had no such file.

**Clear glass turned emerald** (MH, 2026-10-27)
- Brush panes with nodraw faces leave a refracting volume open, which keeps absorbing over metres. Fix:
  `thin_walled`.

**Black water and a navy canal** (PR, 2026-10-26)
- Source draws geometry strictly under opaque water only into its refraction target (gmRTX also has
  `r_waterdrawrefraction 0`), so Remix had no pool floor. Theories about decals and nodraw were disproved.
  Fix: set the translucent flag (2097152) in the water materials' `$flags` at runtime. The Water shader binds
  `$normalmap`, so the tag goes there. A translucent caustic layer inside the water volume then turned the
  water navy; the overlay became an unordered emissive particle (`blend_type 6`).

**Giant tiles on arches and columns** (PR, 2026-10-26)
- `$seamless_scale` triplanar mapping is ignored by Remix; the faces show tiles 16x too large. Unfold the
  faces offline at the real tile size, redraw them from Lua, hide the originals (NO_DRAW flag).

**Lens emission included the trim ring; rails glowed** (MH, BR, 2026-10-27)
- Self-illuminated lamps: the alpha mask times a brightness threshold. Atlases: `emit_rects` limits emission to
  the lamp's part (slum fixtures).

**Aluminium frames turned silver; marble and paving looked wrong under parallax** (MH, 2026-10-27)
- No F0 lift for anodised aluminium (only chrome); marble without height; the paving's AI height read albedo
  blotches as bumps (noise at grazing angles): height 0, gentle normal.

**Parallax on props showed UV seams** (all)
- Height only on world textures; forced to 0 on model textures.

**Interiors too orange; Level 0 radioactive yellow; a cyan cast** (MH, BR, PR)
- MH: kelvins moved (downlights 3400 K, LEDs 3200 K) and purity 1.12. BR: yellow multiplies itself through
  every bounce in a closed yellow room: wallpaper saturation 0.7 and exposure 0.88, purity 1.15, haze 55 m.
  PR: a neutral tile albedo and 5500 K lights (6000 K too cyan, 4800 K too beige).

**PBRify's normal of a pale texture is flat** (PR plaster, 2026-10-26)
- Use the artist's normal map plus high-pass relief from the upscaled albedo.

**Duplicate DDS per material** (PR, 2026-10-26)
- Name textures by source and content digest so materials share them.

**Classification errors** (BR, MH, 2026-10-27)
- `maps/` (cubemap copies) matched a paper rule; stainless matched a decal rule; doors came out as wood; a
  mirror rule anchored at the name's end never matched because the key includes the texture name. Strip
  cubemap names first, order rules from specific to general, check every class on contact sheets.

**Carpet loops read as cobblestones** (BM, 2026-11-09)
- The movie's loop-pile carpets (2-3 cm loops in the source) at normal 1.3 and parallax 0.0016 became a
  pebbled surface up close and on the intro rooms' carpeted walls. Normal 0.75, height 0.0008, the CC0
  carpet scan's normal at 0.45.

**A chandelier's brass glowed** (BM, 2026-11-09)
- The light class's emission threshold (luminance) caught the brass's highlights in the atlas; only the
  candles should glow. `emit_rects` limits the emission to the candles' part (find it from the
  low-saturation white pixels), and the class is metal for the rest.

**`compose.py` failed with "image has wrong mode"** (BR, 2026-10-27)
- Pillow's Gaussian blur does not take 16-bit images: use scipy's `gaussian_filter` on floats.

**Glow masks and screens** (ST)
- With `$selfillum` the base texture's alpha is the glow mask, not opacity: show such textures' colour with the
  mask beside it on contact sheets, or half the sci-fi set reads as magenta. A wall of light strips
  (`stellif_framelights_02`, a tenth of the station) is the light class (the mask's bright texels emit at 16);
  a hull panel with a lamp strip down its seam takes `emissive` 16 from `overrides.json`; consoles' and panels'
  LEDs emit at 6-8 through `emit_selfillum`; screens with pictures glow as a whole (`backdrop` 2.0) behind a
  glossy face.
- Refract-shader windows (`glass/glasswindow_refract01`, `$normalmap` only) come out of stock GMod RTX as an
  opaque blue sheet; they have one live hash for every window (0x0A101376A899C892), which the clear glass
  material takes as an extra hash.
- `WindowImposter` fake skies (cubemap ceilings over the gardens) are not drawn by Remix; the map's skybox
  shows in their place, which on a station in orbit reads as the view out.

**Name traps and terrain blends on two outdoor maps** (FK, BO, 2026-11-22)
- The generic class rules matched "tree" in "street" (street signs as foliage), "rail" in "trail" and
  "railroad" (wooden fences and the railway bed as metal), "pipe" in "concrete_pipe", "rock" in "rocket",
  "water" in "watertower", "window" in "windowframe" (a wooden frame as glass); props_foliage's coast rocks and
  rock clusters came out foliage, a road texture is named concretefloor037b, and BO's bunker doors hold their
  window in their one texture (classed glass by the `_glass` material: no PBR for 209 props). Read the class
  report before the AI stage.
- A terrain blend (WorldVertexTransition) gave both its textures the class of its name and first texture
  (gravel under a grass blend took the grass recipe): `tex_jobs.py` classes each of the two by its own name. The
  RTX package bakes the blends with Remix's terrain baker (its category manager marks them Terrain), so the two
  replacements show as the game blends them.

**Painted steel read as tinted metal** (BO, 2026-11-22)
- Orange crates and green doors, classed "metal" by their names, came out 85 % metallic: olive and khaki under
  white light. `tex_jobs.py` makes a "metal" texture whose source has a mean saturation over 0.25
  `painted_metal` (31 textures on FK, 44 on BO).
- Not every colour change is the material: BO's pipe-room pillar went from deep red in stock to pale grey. Its
  texture is plain grey; stock's red was a red light entity's, and the remaster's wall lamps (`$selfillum`
  lenses) now light it white. Check a view's lights (`lights_near.py`-style listing) before reclassing.

**A `$selfillum` mask over whole panels** (BO, 2026-11-22)
- Valve's freight elevator sheets (`models/props_lab/freightelevator_sheet`, `_sheet2`) mask whole panels: Source
  draws the cab unlit at its own colour. As metal with the metal recipe's glow mask (`emit_selfillum` 8, the
  brightest texels under the mask) the cab's worn spots shone as white blotches; with the mask switched off the
  cab went black. `compose.py`'s `selfillum_rects` keeps the mask only in the listed UV parts (here the ceiling
  grille's glow, the bulb and the indicator lamps; `[]` turns it off) and `selfillum_gain` sets their emission
  (8): the moving cab carries its own light, which a placed light could not. List every emitting texture with
  the share its mask covers first: a lamp's lens covers a few per cent, a panel mask 20-40 %.

**Painted distant views glowed at night** (FK, BO, 2026-11-22)
- The backdrop recipe's emission (1.6) is fixed while the companion's clock turns: BO's distant mountain range
  and its fog band (UnlitGeneric cards) were a glaring white band along the horizon at dusk and night, and FK's
  distant hills and church (VertexLitGeneric, lit in Source too) would glow the same. Without emission
  (`"backdrop": 0` in `overrides.json`) they take the sun and sky like the land around them, and by day they
  look the same. Shoot an outdoor map at dusk and night before calling it done (`times_tour.py`).
- The light recipe's lenses at emission 16 pulled the auto exposure down around them; 8 keeps them white.

**Whole lamps glowing: the RTX package's classic defaults** (AH, 2026-12-01)
- A floor lamp's pole and base glowed as brightly as its shade, in stock and with the remaster, whatever the
  replacement's emission (0 too): the RTX package's `01_classic_remix_defaults.conf` (the classic project's tags,
  deployed under `native-loader/packages/gmod-rtx-remix/<version>/config/dxvk/`) lists both lamp textures in
  `rtx.worldSpaceUiTextures`, which Remix draws unlit at full brightness. The API cannot take a conf list away
  (`RemoveHashCategory` clears only what the API set). Fix: tags for the lit materials too (the same pixels as
  BGRA8888, one texel's lowest bit flipped so they differ from the dark tags of the same texture), whose
  replacements glow by their mask.
- Check a map's hashes, offline and live, against every hash list of the deployed classic defaults before tuning:
  showcase maps carry tags there (on Atmospheric House world-space UI on both lamp textures, decal on the window
  glass, particle and decal on `tools/toolsblack`).

**Flat `$phong` masks and `$selfillummask`** (AH)
- The interior pack's props all have `$phong` with a bump alpha of 1.0 everywhere: no specular mask to tell metal
  by. `tex_jobs.py` records `$phong` and `$basemapalphaphongmask` (as Half-Life 2's does) so a varying mask is read;
  with a flat one the appliances and prop sheets stay dielectric (glossy enamel).
- Lamps whose glow mask is a texture of its own (`$selfillummask`, greyscale RGB, beside a DXT1 base): `tex_jobs.py`
  decodes it with the bump and the envmap mask, `compose.py` takes it as the glow mask instead of the base alpha.
- `build_mod.py` named a "from" material's DDS files after the material: four lamp tags encoded copies of the
  lamps' maps (75 MB). A composed map's file is named after the folder it was composed in.

**A map of 4,448 textures: AI by visibility** (GM, 2026-12-02)
- A mall of 42 stores, each by another mapper, packs 4,448 textures: all of them through the local AI would take a
  day of GPU time and a package past 4 GB. `tex_jobs.py` keeps world textures with at least 0.002 % of the map's faces
  and props whose instances times their texture surface reach 20,000 (1,727 jobs); 4K only above 0.2 % of the faces,
  2K above 0.01 %, props at 1K below a visibility of 100,000. The share counts hidden rooms too: a sky wallpaper in a
  secret aquarium below the map was 11 % of all faces.

**"Glass" that draws opaque** (GM)
- Mappers give TV pictures, liquor labels "with glass", nameplates, painted windows and lamp lenses
  `$surfaceprop glass`, and the name rules match "glass" in such names. A texture is a pane only where a material
  draws it see-through (`$translucent`, `$additive`, `$alphatest`, a refract or shattered-glass shader); an opaque one
  takes the opaque windows' recipe (`facade_glass`: glossy, flat), an unlit one the backdrop's. Where one material
  draws a texture as a pane and another opaquely, the pane wins (one replacement serves both), unless a material
  makes it glow (`$selfillum`).

**Unlit pictures glow; lit distant views do not** (GM)
- The closed stores show photos of interiors on unlit brushes (36), with LED backdrops, signs, screens and white
  light panels: under the path tracer they were lit like paint, dark at night. Every opaque UnlitGeneric texture
  takes the backdrop recipe (its colour emits; a colour-only AI job, kept whatever its visibility); see-through ones
  (text panels, holograms, glows, static) stay the game's. The 3D skybox's city is lit in Source, and a self-lit
  backdrop would glow at night (BO's lesson): a backdrop name on a lit material is a `facade`.

**Glass at scale: generated from how Source blended** (GM)
- 74 see-through glass textures are too many to write by hand. `gen_glass.py` writes their translucent materials
  into `overrides.json` by the original's blend: an additive pane (a painted reflection) is clear with a 3 % film,
  an even alpha (a grey sheet) clear with a 5 % film, a patterned alpha (frames, wire, grime, labels on bottles)
  keeps what is more opaque than the pane's own level and the pane clear, frosted and foggy names keep the alpha as
  drawn. The tint is what Source let through, `1 - k * alpha * (1 - colour)` over the wall thickness. Alpha-tested
  cutouts, window stickers and animated textures stay the game's.

**Textures the classic defaults draw as particles** (GM)
- The RTX package's classic defaults list six of the mall's glass textures, a grass and a shutter texture as
  particles (`rtx.particleTextures`: no shadows, approximate translucency), which would undo their glass and PBR.
  `gen_tags.py` writes a tag for each (the same pixels as BGRA8888, at most 512 px: a tag needs only its own hash, and
  gm_construct's 2048 px grass would have been 21 MB) and the add-on's generated `tags.lua` binds it to all 42
  materials, slot by slot; a glass tag's hash goes into the pane's material (`extra_hashes`). The decal list's 108 hits
  are the usual smart-marked world textures: nothing to do.

**Live hashes from the tracker's dump** (GM)
- `RemixMaterial.GetAllTextureHashes(material)` returned nothing for every material. A sweep of 60 floor spots, four
  directions each (two minutes), then `RemixMaterial.DumpAllTextureHashes()` gave 4,728 tracked materials, 4,525 of the
  map's; 194 textures hashed differently in game, merged by `tex_jobs.py`.

**Uncompressed textures hashed as the game uploads them** (VP, 2026-12-06)
- 24 of the map's 132 textures had live hashes unlike their predictions: every BGR888 texture (the chairs' and
  railings' atlases, the mural, the shower tiles). D3D9 has no 24-bit format, so the game uploads BGR888 as BGRX with
  X = 0, and `tex_jobs.py`'s `top_mip` hashed the three stored bytes. Pad each pixel with a zero byte before hashing
  (checked against four live hashes); what still differed were the RTX fixes' solid-colour textures. Every pipeline
  copy before Vacation Pool's (`source/gm_vacationpool_rtx/tools`, fork branch `claude/vacpool-rtx`) predicts BGR888
  wrongly; their live-hash merge covered what the tours drew, and a BGR888 texture never drawn kept a wrong key.

**A sunroom roof drawn as opaque swatches** (VP)
- The pool hall's roof was two flat 16 px swatches, tan panels and a blue ridge, opaque in Source with `$surfaceprop
  glass`: under stock RTX a closed ceiling, the hall lit only through its glass wall. The ridge became thin-walled
  tinted glass (transmittance 0.62, 0.78, 0.92 at 0.25), the panels opaque with thin-opaque transmission (diffuse 0.78,
  0.68, 0.56; subsurface transmittance 0.92, 0.82, 0.66 at 0.4; scattering albedo 0.92, 0.86, 0.76): they glow from the
  sky and pass the sun diffused, which draws the roof's grid on the deck and the pool's floor. Their hashes were first
  the RTX fixes' solid-colour textures, taken from the live game (`extra_hashes`); in the user's game the published roof
  was flat tan and blue again and the hall orange (2026-12-06): the live hashes matched none of the later starts. The
  add-on now gives these materials and the white paint their own textures back (`mapTextures`, `KeepMapTextures`).

**A hot tub's additive bubbles** (VP)
- The hot tub's bubble layer (`UnlitTwoTexture`, `$additive`, two scrolling sheets) drew as a glowing white disc. As
  alpha-blended white foam lit by the room (`blend_type 0`, coverage from the bubbles' brightness) it passed by day and
  read as murky grey clouds at night: left out (IGNORE), the tub calm under RTX Water's pool profile like the pool.

**Soap bubbles made glass were gone: a translucent unlit film is Remix's emissive blend** (FA, 2026-12-16)
- The map's drifting soap bubbles (UnlitGeneric, `$translucent`: a pastel rainbow film at 3.5-18 % alpha with opaque
  white glints, on animated `prop_dynamic` clusters) were made clear thin-walled glass with the panes. Under RTX they
  were all but gone: a few colourless spheres, dark discs where they mirrored the sea (the user's report).
- Source's blend is behind x (1 - a) + colour x a. Remix's emissive blend (`use_legacy_alpha_state 0`,
  `blend_enabled 1`, `blend_type 6`) is the same sum: an unordered layer composited by weighted-blended OIT, behind
  x (1 - a) + 4 x a x emission (4 is `rtx.wboitEnergyLossCompensation`), a the albedo's luminance as the shader reads
  it. A mod's DDS keeps its stored format (BC7 UNORM), and the opacity is taken before the shader linearises: an
  albedo that is a grey of the original alpha, byte for byte, gives Source's opacity, and the emission is the
  original colour (`gen_bubbles.py`).
- `blend_type 1` (AlphaEmissive) is the wrong mode for a faint film: its opacity is the luminance times alpha and its
  emission is weighted by alpha again, so the glow falls with alpha squared. It suited the jellyfish's layers at
  26-74 % alpha.
- The exact sum (intensity 0.25, a quarter of the unlit recipe's 1) all but vanished against a sunlit sky, whose
  auto-exposure darkens what emits; 1 matched the original's film and glints near and far. A/B without restarts:
  rewrite the development mod's `materials.usda`, the runtime hot-reloads a sublayer too (`rtx.usd.reloadOnChanged`,
  `rtx.usd.watchDependencies`).
- A `prop_dynamic` animates on the client: a server `SetPlaybackRate(0)` and `SetCycle` do not freeze it for matched
  shots.
- After a session with the map's package its add-on stays deployed until the loader's next start without it, so the
  development links cannot be made at once: a development launch straight after one ran without the remaster. Check
  that the add-on started (its weather line) before reading the shots.

**Props counted by the skin they are placed with** (AA, AM, 2026-12-06)
- `inventory.py` counted every material of a model. The Sims 2 props carry up to 13 skins (colour variants): counted
  with all of them the apartment had 591 textures; counted by the placed skin's family and the mesh slots that skin
  draws (`mdlgeo.meshes`, `texture_index`), 195. The pipeline copies from gm_atmospheric_apartment's on count this way.
- The same count tells lights apart: the mall's fluorescent fixtures are placed with their off skins, and only its 12
  round inset lights with the lit one (`gen_lights_fix.py`, `skins`).

**What looked like glass or blinds was a Refract shader** (CA, 2026-12-06)
- Opaque periwinkle sheets filled the offices' window frames, under stock RTX too, and stayed when the glass switch hid
  the indoor glass and when the venetian blinds were hidden. `RemixMaterial.DumpAllTextureHashes()` listed every
  glass-like material with its hash: `milkmanmaps/glass_refract`, a `Refract` material (a concrete normal map, blur 1)
  with no colour texture, whose flat normal map Remix drew as the surface (the ST row in SKILL.md's table). A hand
  material on that live hash (the indoor glass's film pane) made them glass. Look up the hash from the dump before
  theorising from colours: a flat normal map's blue matched the blinds' normal map too.
- A mirror can be any material: the bathroom mirror is a model drawn with a metal pillar's material used nowhere else
  (`where.py` finds the model, `mdl.materials` its material); a silvered hand material on that texture's hash.
- A walkable roof deck named `metal_roof` came out metallic and mirrored the sky; stock draws it matte grey. A class
  rule to `painted_metal` and a matte `rough` override.

**A checker tinted per material, and an emissive replacement** (FX, 2026-12-08)
- One grey checker (`flux2/missing`) drew six materials, each tinting it with `$color` (magenta, red, green, blue,
  yellow). The unlit backdrop recipe made it emissive from the untinted texture, so every room turned pink. Check unlit
  textures shared by materials with a `$color` before giving them an emissive replacement; this one was left to Remix (a
  `skip` class and a `"drop": true` material in `overrides.json`: compose.py keeps a composed entry whatever its class,
  build_mod.py drops it). Later the same day each tint got a tag texture (the tinted pixels at 64 px: only the hash
  matters) and an unlit material composed from the tinted image.
- In `overrides.json`, a hand material with `"textures"` takes those textures' hashes and ignores `"hashes"`: a tag's
  hash goes in `"extra_hashes"` beside them (the mirror tag was dropped silently and the mirrors drew as grey quads).

**Autumn leaves lit green** (FX)
- The foliage recipe's light-through colour (`transmission.albedo`, a grass green) turned the deciduous tree's autumn
  leaf and twig cards lime where the sun lit them from behind. A per-texture `transmission` override (a warm brown for
  the leaves, `null` for the twigs) in `overrides.json`.

**A LightmappedReflective floor is not glass** (FX)
- `classify.py` called every LightmappedReflective material glass; gm_flux2's `flux/wood_reflective` is a wood floor
  Source drew 25 % mirror. Class it as the floor it is (`wood_floor`) with a low roughness.

**`$selfillum` is added at its own tint** (GA, 2026-12-09)
- Source adds the base texture times `$selfillumtint` under the mask (the base's alpha; the whole texture when it has
  none) whatever lights the room. compose.py's light class emitted eight times its brightest texels (the garage's
  ceiling panels blew out) and lit a mask-less lamp shade in spots. `gen_selfillum.py` gives each `$selfillum`
  texture `emit_source` at its tint read from the VMT (the inventory does not keep it): `{r g b}` is 0-255, `[r g b]`
  0-1 and may exceed 1 (`[10 10 10]`; capped at 3, Source saturates there).
- Glowing surfaces light the room under path tracing: the darker shades darkened two apartments by about half a stop,
  which the room exposures then took back.

**A reflection trick under a see-through floor** (GA)
- The garage floor was a `$translucent` model over a Water-shader sheet and its underside ("set Water detail - Reflect
  All"). Clearing `MATERIAL_VAR_TRANSLUCENT` (2097152) in `$flags` while the map runs makes the floor opaque (the
  replacement glossy); the water planes are left out by their own textures' live hashes. Check those first: the sheet's
  `$bumpmap` was `tools/toolsblack`, which black frames draw too, and an IGNORE on it would have hidden them.

**Source's fog as Remix volumetrics** (CC, 2026-12-10)
- Source's `env_fog_controller` fog is unlit and leaves the sky alone; Remix's volumetrics are lit and cover the sky
  too. An infinite medium (`rtx.volumetrics.enableAtmosphere False`) dimmed the sun to nothing: a distant light's ray
  is attenuated over five measurement distances (`maxAttenuationDistanceForNoAtmosphere`), so a dense haze left every
  surface black. The "atmosphere" is a solid ball of fog whose top lies `atmosphereHeightMeters` over height 0 under
  the camera (`planetCenter` is the camera projected onto the plane through the world origin, minus the radius): with
  the top just above the highest place (10 m here), a view across the towers crosses a long path and the sky overhead
  a short one. `atmosphereInverted` puts the fog above the plane, and a small planet radius makes the ball round.
- Remix counts 100 units a metre in GMod (`getMeterToWorldUnitScale()` is 100 x `rtx.sceneScale`, 1 here): "10 m" is
  1,000 units, a haze of "100 m" 10,000. In-scattered light is gathered only inside the froxel grid
  (`froxelMaxDistanceMeters`, 20 by default); beyond it the medium only darkens what it covers, so raise it to the view
  (300 cost nothing measurable).
- Strong forward scattering (0.7-0.8) cleared the sky away from the sun but blazed white towards it, with a hard edge;
  0.3 kept the haze even, as Source's is. A place deep under the layer (a void's floor 200 m down) stays black: a zone
  with a thinner haze while the camera is down there lets light in.

**A map's colour-correction table** (CC, 2026-12-10)
- `color_correction` with a `.raw` table (32^3 RGB, red fastest) is part of the original's look, and Source applies it
  to the finished frame; Remix does not. gm_concretecity's lifts green by about 40 % in the shadows and middle tones and
  leaves the highlights alone. The runtime's `rtx.tonemap.colorBalance` is one gain in linear light after the tone
  curve (values up to 1): the table's least-squares gain (`helpers/lut_fit.py`) left the hue 31 degrees off, a greener
  0.66 1 0.71 24-26. What reaches the screen unlit, the sky's faces, can carry the table itself: through the table in
  sRGB, then divided by the colour balance (`grade_sky.py`).
- Shoot the original with the table off too (`mat_colorcorrection 0`): it shows what the table does (here the hue moved
  46 degrees) and what the lighting must do instead.
- A colour balance for the map's own dusk turns a daytime sky green: set it only while the add-on owns the sky
  (`withSky`), with the fixed exposure and the haze, so the player's RTX sky gets the package's values back.

**The sun of a light_environment, and the sky's hashes** (CC, 2026-12-10)
- With the pipeline's `SunDirection` (the direction away from a sun at `azimuth`), a `light_environment` with angles
  "-40 -40 0" needs an azimuth of 140, its yaw plus 180: at 320 every shadow fell on the wrong side of its wall. Check
  the shadows against the original's frames before anything else.
- Under the RTX package (DirectX level 80) the HDR sky materials fall back to `UnlitGeneric_DX6` and draw the LDR faces
  (`$basetexture`, BGR888): their predicted hashes apply. `RemixMaterial.GetAllTextureHashes` on the sky materials gave
  each face the neighbouring face's hash (and none for some), so the "live" sky hashes are not to be used.
- Below the horizon the sky faces of an HL2 sky are a dark band that Source's fog covered; from above a haze layer it
  shows as a navy stripe. Give those rows the horizon's colour, smoothed along the horizon (a copy of the row drew the
  clouds as vertical streaks).

**Detail sprites under RTX** (CC, 2026-12-10)
- `detail.vbsp`'s grass and flowers (`detail/detailsprites`) are missing in stock RTX: the classic defaults list the
  atlas in `rtx.ignoreTextures`. A tag of the same pixels (`gen_tags.py`'s PARTICLE list) gives it a hash of its own,
  and its replacement is a foliage material (an AI job kept with `tex_jobs.py`'s `keep`: the atlas has no faces or
  prop instances). Under a warm sun the foliage recipe's transmission turned every tuft orange: `albedo_tint` (a
  per-channel gain, compose.py) and half the transmission. They cost up to 2 ms a frame at 4K where they are in view.

**Exposure by place on a stacked map** (CC, 2026-12-10)
- A stub `zones.lua` (`default = 0`) wins over `sh_config.lua`'s `exposure`: every tour ran at 0 EV until the real
  zones were written. Check `CCTRTX.evNow` in the game before calibrating.
- `gen_zones.py` gave each cluster to the camera nearest its centre; a void floor's clusters are so large that their
  centres lay nearer to cameras on the towers, and calibration then corrected a region other than the one the frame was
  taken under. A camera now owns its own cluster and height counts three times; `helpers/recal.py` rebuilds the regions
  from the EV each camera was really shot at.
- `calib.py` clamped the absolute EV to -3..+3; this map's places run from -0.6 to +4: clamp the correction instead.

**What a session teaches about itself** (CC, 2026-12-10)
- The 3D skybox room is part of the world: with the RTX package's whole-map drawing it showed as a miniature floating
  in the sky. The camera's PAS (`cctrtx_vis pas`) leaves it out; its contents are drawn at true scale. At true scale
  the towers cost up to 6 ms a frame where they fill the view (rays that went to the sky hit them); their trees 0.5 ms.
- A development session with many hot reloads of the mod and live option changes grew to 32 GB of video memory in an
  hour and a half and ended in `VK_ERROR_DEVICE_LOST`; fresh sessions held 9 GB. Restart before measuring.
- Under RTX this map floods the console with `R_DrawDecalsAll: overflowing m_aBatches` (stock too): the tools read
  console.log, so a command could time out; retry once.
- Measure the tone curves per map: Psycho17 was closest here (GT7 on GTA V Apartment).

**A day map under the RTX package's sky: exposure as a bias** (CR, 2026-12-10)
- GMod's painted sky (`env_skypaint`, `skyname painted`) is a gradient the path tracer cannot draw: keep the RTX
  package's sky (`sky = nil`, gm_fork's choice), whose day starts at the map's sun with "Follow the map's sun". For the
  original's frames and the calibration tour, stop the clock there: `nativeloader_sky_follow_map 1`, then
  `nativeloader_sky_time_passes 0` a moment later; setting `nativeloader_sky_hour` takes the sun off the map's (the PoC's
  archived settings may already hold follow 0 and hour 14 from earlier runs).
- Stock RTX's auto-exposure brought every place to the same middle grey: the sunny park 0.6-1.2 EV darker than the
  original, its dark store rooms and the metro tunnel up to 2.5 EV brighter. With the player's clock a fixed exposure
  would leave nights black, so auto-exposure stays on and each place takes a bias (`rtx.tonemap.exposureBias` is applied
  after the meter): calibrated by day, faded with the daylight while the camera sees the sky straight up
  (`M.NightLevel()` from the companion's `rtx.atmosphere.sunElevation` calls). Median -0.02 EV against the original.
- Recalibrate after choosing the tone curve: Hable brightened the middle tones by 0.26 EV against Psycho17.

**Tour cameras and their zones** (CR, 2026-12-10)
- `anchor_cams.py` writes the soundscape group as each camera's `region`; `calib.py` then averaged a dark store room with
  a white corridor. Give every camera a region of its own before calibrating.
- Two cameras in one visibility cluster (a park's clusters are large): `gen_zones.py` gave the cluster to the first,
  and the second camera kept whatever the first measured (0.77 EV off). A shared cluster now takes their mean. A camera
  whose point falls in a solid leaf looks for its cluster a few units around.
- A view of Source's HDR original is itself auto-exposed; a white corridor blown out in the original (mean 0.60) took
  half its measured correction, as gm_concretecity's colonnade did.

**Lamps that cost the most** (CR, 2026-12-10)
- The remaster's 171 lights cost 1.7-3.6 ms a frame at 4K (`abtest.py`: base against `nolights`), about 3.3 ms inside
  whatever their number or shape: spheres instead of rects saved 0.4-1.0 ms, the lights' volumetric share 0.1-0.5, the
  direct light's sample counts 0.1-0.8. Any local light in view starts the path tracer's direct-light work, which stock
  RTX barely does on such a map (its lamps are fixed-function lights around drawn models). Report it as the price of
  real lamp light and leave the switches (`crnrtx_fast`, `crnrtx_cull`, `crnrtx_lights 0`) for slower cards.
- On an open map every camera's PAS holds every light. Under the open sky, lights within 1,500 units only
  (`outdoorLightRange`) saved 1.6-1.8 ms on the park's cameras with nothing visible lost.
- In an A/B, destroying and creating Remix API lights under the same hashes in one Lua call left them dark (the
  runtime applies the destruction after the creation): make the new ones a moment later (`timer.Simple`).

**A mapper's fake glow in front of each lamp** (CR, 2026-12-10)
- The map set a faint point light (brightness 20) 10 units in front of each of its 134 wall bar lamps, Source's glow.
  As Remix lights they were 133 bright dots in the polished floors; the fixture's own light is that glow, so
  `gen_lights.py` folds such fills into the fixture (`absorb` in the kind's style). A wall bar's rect light sits just
  off its lens (`shape "face"` with `face_offset`), or it starts inside the bar's front face.

**Colour that the light moves** (CR, 2026-12-10)
- The image model returned the lawns greener and brighter; `oai_tex.py --prepare` now moves each answer's mean
  brightness and chroma (and the chroma's spread, 0.5-1.5) to its source's before the second pass. `compose.py`'s style
  lock fixes the low frequencies anyway; this keeps the fine colour's spread too.
- Under the path-traced sun and sky the lawns still read yellower and greyer than the original's (hue 100-113 against
  118-125 degrees): Source lit them with a near-white sun and a blue ambient. `albedo_tint` after the style lock fixed
  it (0.58 1 0.64: hue 122 against 122.5). A recipe's `saturation` works before the lock, which undoes it.
- Path tracing bleeds a sunlit orange wall's colour onto the dark steel and white walls beside it; Source's baked
  light had none of that. Check the material's own colour (`helpers/tex_means.py`) before calling it a texture bug.
- Lawns whose materials name no `%detailtype` have no detail sprites in the original: no grass tufts to bring back.

**A tag of a stock atlas needs a hash of its own map's** (CR, 2026-12-10)
- `gen_tags.py` wrote the same pixels for `detail/detailsprites` on two maps, so both packages replaced one hash and
  the one sorting first would have dressed both maps' grass. The tag's corner texel now takes a colour from the map's
  name (its alpha kept).

**A texture's name may lie** (CR, 2026-12-10)
- The author's names may lie: this map's `cum/water1-3` are the pond's concrete panels (classed `water` by name).

**A game's own normal map under a gloss** (GA, 2026-12-10)
- GTA V's slate tiles carry a stone relief in their own normal map, which Source shows only in the diffuse light
  (`$envmaptint` 0.01). Glossy (the tile class, roughness 0.23) it mirrored every lamp as crumpled waves; matte (0.5-0.7)
  it is the original's slate. Read a material's `$envmaptint` before giving its class's gloss. Glazed tiles in general
  kept a third of the AI relief and no parallax.
- Pendant shades whose inner and outer faces lie on each other show both, mottled, under the path tracer (stock RTX
  too); the material's `$nocull` was already 0, so it is the model's geometry.

**The upscaler turns a baked detail into pebbles** (GA)
- The main walls' plaster had a concrete detail baked in at 0.2; the upscaler made it a pebbly stucco. A smaller
  colour lock (`style_sigma` 0.003: 12 px at 4096) keeps the plaster as smooth as the original.

**A map built from a game's exports: the game's own maps, not AI** (OD, 2026-12-16)
- The map's author kept a binding of every Source material to the game material it came from (its maps, their UV set,
  scale and offset, its floats, colours and keywords), so each replacement is made from the game's maps in the Source
  texture's own UV space (`game_pbr.py`): correlate the Source texture with the game's base map, mask and normal-map
  alpha to learn which space it is in, in absolute value (a tri-channel tint turned one wall's brightness over: -0.997);
  a texture of one colour has no space to keep.
- Unity-style lit shader conventions that held there: NRO = normal RG (OpenGL: flip green for Remix), roughness B,
  occlusion A; MRO = metallic R, roughness G, occlusion B. A 4x4 default MRO (R 0, G 1, B 1) means non-metal whatever
  the `_Metallic` float says: the white wall panels carry 0.874 and came out silver until the map's red was taken.
  `_EMISSIVE_MASK` with channel 3 reads the normal map's alpha (the light fittings' LED bands, 0-0.47); emission is that
  mask times the HDR `_EmissiveColor`, at 2.0 in Remix for the corridors' panels to blaze as in the game. Leave
  `_AlbedoAffectEmissive` out where the albedo under the glow is a dark LED grid: it kept a fifth of the light.
- PIL resizes an RGBA image premultiplied: the floors' base maps are RGB under alpha 0 and came out black. Resize
  the bands one by one.
- Write `enable_emission` as a `bool` (`True` in Python): every panel stayed dark while it was an `int`. The runtime's
  reader takes integers as well (`rtx_usd_value.h`, read 2026-12-21), so the type may not have been the whole cause.
- One Source texture shared by game materials of different colours (the ceiling fittings in warm white, blue, light
  blue and red) takes a tag per material (`tags.lua`), each with its own replacement.

**Additive layers lose their tint under Remix** (OD)
- Symptom: a pale haze over the whole planet; holograms at one brightness.
- Cause: the RTX package's emissive blend override glows every additive draw at one level (10) and Remix never sees
  Source's `$color2` (0.02 to 2.5 there): the planet's cloud flow, drawn by Source at 0.1, became a veil.
- Remix glows an additive draw's **albedo** at that level and ignores a replacement's own emission: three times the
  emission changed nothing in the frame, another albedo did. Fix: a replacement for each layer Source dims (tint under
  0.9; per frame for short animations) whose albedo is its texture times the tint in linear light, at the texture's own
  size (text and lines); a layer Source brightens cannot go above 1 and keeps the game's texture. The faint long
  animations are left out (`nodraw`: `$flags` bit 4 from the add-on).

**Floating holograms filed as decals draw nowhere** (OD)
- Symptom: the bridge's holographic panels (static props of additive screens in front of the window) missing under
  RTX, though their textures were uploaded (`RemixMaterial.GetAllTextureHashes`), in the camera's own cluster, and a
  client-side copy of the model showed nothing either.
- Cause: the RTX package's categoriser had filed their textures as static decals (`GetHashCategory` 4096,
  `1 << 12`), which Remix projects onto the surface beneath: a panel in the air has none.
- Fix: the add-on clears the bit (`RemoveHashCategory`, then the other bits back) for every hash of the map's unlit
  materials, every frame of the animated ones, looked up live by material (`holograms.lua`). Check a missing
  translucent or additive surface's category before anything else.

**A sheet of several textures is one Remix material** (FA, 2026-12-19)
- The author's performance build packed textures into sheets (foliage families, 43 signs on 14 boards, reefs, lamp
  colours) and the flat merge made atlases: one texture each, so one replacement each. `gen_sheets.py` lays every
  member's composed maps (or glass layer) into its cell in the game's layout at the members' own resolution, makes a
  constant the members do not share (roughness, metallic, a lamp's diffuse colour) a map of their cells, written at 64
  texels when no member has a map of that kind (75 MB less on the sign boards), and takes what can only be one value
  (subsurface settings, the glass tint) from the member the map shows most.

**BGRA8888 without an alpha flag is hashed as BGRX with X = 0** (FA, 2026-12-19)
- The opaque atlases' live hashes (BGRA8888, neither ONEBITALPHA nor EIGHTBITALPHA) were XXH64 of their texels with the
  alpha byte zeroed (`fa_flat_glaze` 0x89488931F0E21550); the glass atlas, with EIGHTBITALPHA, hashed its stored bytes.
  `tex_jobs.top_mip` predicts it since. The sheets' RGB888, RGBA8888 (with the alpha flag) and DXT1 followed the
  earlier rules.
- A live check that compared `"0x..."` with `"0X..."` reported every hash wrong: compare hashes as numbers.

## AI albedo with OpenAI's image model

**Re-rendering each albedo before PBRify** (AG, the user's request, 2026-11-18)
- What worked: the image edit endpoint (`POST /v1/images/edits`, JSON body with the texture as a data URL,
  `gpt-image-2.6-sunburst`, `quality high`) asked for the same image with real surface detail and nothing
  moved, one prompt detail per class (`oai_tex.py`). Every result is scored against its source before it
  is kept: blurred-luminance cross-correlation, edge correlation, the 90th percentile of local shift by
  phase correlation (tiles without a clear peak left out), brightness and contrast; a random surface
  (concrete, plaster, carpet, fabric) is judged on brightness and contrast only, since its detail is drawn
  anew. 182 textures sent, 144 kept; 38 refused (parts moved 20, layout changed 17, brightness 1) keep the
  DAT upscale. Tiling textures are generated with a margin of their own wrapped edges, and the step across
  each wrapped edge is spread over a band; check them as 2x2 sheets. About 24 US dollars in all at the
  published per-token prices (input 8, output 30 per million tokens).
- The endpoint's limits: both sides multiples of 16, the longest at most 3840 (4096x4096 is refused even
  where a model is said to make 4K), at most 8,294,400 pixels, an aspect within 3:1 (a 2048x672 strip was
  refused after rounding: round the short side up, pad a thin strip with its own edge to 3:1 and crop it
  back). The square maximum is 2880; larger targets are scaled up after.
- The key: read from the environment only, never written into a tracked file, a log or a memory; delete
  its copy when the work ends.
- Calibrate the normal strength per class against the artist's own bump maps (the xy spread of the
  composed normal next to the bump's): CS:GO's plaster and cast concrete are nearly flat, and the first
  recipes read as stucco.

**Spending the usage where it shows** (OF = cmdr_office_summer, CS:GO's cs_office in summer; the user's
request "avoid wasting usage", 2026-11-20)
- The cost is nearly all output tokens, and they grow with the output's size, not linearly: quality high,
  2.6 Sunburst, about 3570 tokens for a 2048 px result and 4930 for a 2560 px tiling canvas, 1540-1760 for
  816-1024 px. Price per million: 8 in, 30 out; in a batch 4 and 15.
- `oai_tex.py --plan` decides per texture before anything is sent: reuse what another remaster already
  kept (same Remix hash: 21 of cs_office's textures came free from gm_csgoagency's), skip what the model
  cannot improve or what nobody sees (lights, decals, sky, signs, artwork and lettering, the 3D skybox's far
  facades, flat or animated textures, surfaces under 0.02 % of the map, small props), skip patterned world
  textures that are not heroes, send the rest: heroes at full size, the rest at half size, which DAT then
  doubles. Agency sent 182 and paid for a second tiling pass; cs_office's plan sent 146 in one pass (the
  wrapped margin from the start), about $5.60 estimated in a batch.
- The Batch API takes `/v1/images/edits` (the request body as in a synchronous call, the source as a PNG
  data URL in a JSONL line) at half the price. The guide names only the 2.5 models; a one-request test batch
  showed 2.6 Sunburst works too (validated, completed). Keep a batch's input file under the 200 MB limit
  (`BATCH_FILE_BYTES`, 150 MB; 142 requests were 108 MB). A batch takes its time: the single-request test
  finished in 14 minutes, the 142-request batch in 55 (138 done after about 37, the last four held it
  to the end); build, tour and measure with the local upscales meanwhile and swap the colour in after.
- The result on cs_office: 146 answers, 134 kept (92 %; Agency kept 79 %), 21 more reused free, $7.88 in all
  with the pilots (176,640 tokens in, 428,883 out), against about $24 for Agency's 144: about 65 % less per
  kept texture. The 12 refused: two of the nine brick walls (layout changed), a steel beam texture and nine
  prop atlases (parts moved); they keep the local upscale. A plan that skips non-tiling textures OpenAI will re-render also halves the
  local DAT stage (their colour comes from OpenAI and the maps are made from it).
- A small synchronous pilot settles model and quality before the batch (about $1.50 on cs_office): 2.5
  Sunburst exaggerates contrast (asphalt aggregate turned into bright pebbles; contrast 1.8 against 1.0);
  2.5 at medium costs a quarter of high's tokens and looks the same as 2.5 high; 2.6 at medium saves only
  17 % and is visibly softer. 2.5 refuses the `complexity` parameter (no charge). Chosen: 2.6 Sunburst, high,
  in a batch. Move the pilot answers you keep into the run's folder so the batch skips them.
- Patterned walls can pass: both of cs_office's cinder block and brick heroes kept their layout in the pilot,
  where Agency's tile grids failed. Pilot the heroes of a pattern class rather than skip the class.
- A kill pattern for one script can match another: `ai_tex.py` is a substring of `oai_tex.py`, and stopping
  the AI stage stopped the batch poller too (restarted; the batch at OpenAI was unaffected).

**A larger map for less** (ST, 2026-11-20)
- The plan over 384 textures with jobs: reuse 20 (18 from cmdr_office_summer, 2 from gm_csgoagency; `--reuse`
  now takes several work folders, the first that kept a texture wins), skip 222, send 136 (57 full, 79 half).
  A five-hero synchronous pilot ($0.82) checked that sci-fi hull panels keep their layout, then 131 requests in
  one submission (two input files, 150 and 11 MB: the first finished in about 25 minutes, the second waited
  about 30 before it started). 136 answers, 114 accepted by the scorer and 4 by eye, 18 refused; $6.11 in all
  (157,988 tokens in, 337,780 out), about $0.05 per kept texture.
- The scorer refuses a near-flat dark panel whose rivets stayed in place (luminance correlation 0.75-0.81:
  too little structure); look at such refusals before re-sending. Foliage atlases did badly here (5 of 7
  refused), while the office's mall trees were reused.
- `oai_tex.py --prepare` blends a tiling answer's edges with the local DAT upscale read from `work/ai_dat`:
  copy those there before the `jobs_oai.json` run rewrites `work/ai`.

**Realtime requests** (MP, 2026-11-21)
- The user asked for realtime requests instead of the Batch API, at twice the price ("Don't submit batch job,
  submit realtime job to OpenAI even at more cost"): pilot, then `oai_tex.py <names> --gen full|half` (parallel
  workers); a refused answer is sent again with `--force` (without it the tool returns the saved answer). The
  batch already running was 70 of 73 done when the user asked; its last request was cancelled.
- A texture with Source `$detail` is decoded with the detail baked in at up to 4096 px (`work/src_detail`): its
  canvas with the tiling margin was 5120 px (47 MB as PNG), which the endpoint refused as "invalid input image
  file", in the batch and synchronously. `MAX_INPUT_EDGE` (2048) sends a larger source at that size; the
  answers kept the painted bay lines in place.
- A soft-edged mask tolerates a small shift: the puddle floor's answer moved parts by 2.1 px (90th percentile),
  over the 1.5 px every kept layout must meet, while its water mask has a soft rim: `SHIFT_TOLERANCE` gives that
  class 3 px. 72 answers kept and 4 refused (a rewritten print, moved tile scratches, two brightened props);
  $4.44 in all (batch $2.88 for 66, realtime $1.38 for 10 and the 4 batch answers they replaced), about $0.06 a
  kept texture.
- The first local pass can leave out the props OpenAI re-renders (their maps come from the answer), not the
  tiling textures: `--prepare` blends a kept layout's wrapped edges with the local upscale in `work/ai_dat`.

**The user's allowance to refine the base material** (FK, BO, the user's request of 2026-11-22)
- The prompt asks for the material refined (soft areas sharpened, artefacts and baked lighting taken out) with
  the layout kept; the brightness may move 0.08; an answer whose every edge stays (edge correlation 0.85) may
  change its tones (luminance correlation down to 0.80), never on foliage, whose alpha must still fit.
- FK's grass came back lighter and yellower, lime on the open slopes: `compose.py`'s `match_source` pulls a
  recipe's mean colour back toward the original's (0.7 for grass), the new detail kept.
- FK sent 150 (55 full, 95 half), kept 134, reused 33 free, $12.23; BO sent 120 (40 full, 80 half), kept 103,
  reused 100 (86 of them FK's), $8.32. Realtime throughout.
- Local results reused too: `seed_ai.py` (FK's tools; it copies since FX) hard-linked another remaster's
  `work/ai/<name>` for a texture with the same Remix hash and the same job (size, tiling, upscaler, maps, detail bake)
  and writes this map's `done.json`, so `ai_tex.py` skips it (FK 36 of 386 jobs, BO 131 of 422). Seed from a donor's
  first pass only, as copies: the links let this map's second pass write into the donor's folder ("The kept first pass
  and other remasters' results written over through hard links", below).

**Bands moved by the tileable step** (FK, BO, 2026-11-22; found on FK's cliffs)
- Symptom: cave and cliff walls in wormy rock with grass patches halfway down; a wall's rusty top edge or
  painted stripe repeated in the middle of the wall at the tile's left and right edges; a road's verge in the
  middle of the lane. The answers themselves had kept those bands: a cliff profile with grass on top, a rock
  band and gravel, the verges, the stripe.
- Cause: `--prepare` makes a redrawn random surface tileable with a copy shifted half a tile both ways, blended
  in along the edges, which there shows the copy's middle: halfway down the left and right edges, the top row. It
  also falls back to that blend for a kept layout whose local upscale is not in `work/ai_dat`.
- Fix: `oai_tex.py`'s `banded_axes` marks an axis whose row or column mean profile (512 px, lightly smoothed)
  swings by more than 1.5 standard deviations of luminance or a colour difference (the bands measured 2.3-3.9;
  gravel, grass, sand and dirt 0.4-0.9). The copy is shifted only along the other axes; a banded axis gets its
  wrap step spread (`seamless`). Run `keep_dat.py` before `--prepare`, made to copy (below). A variance share
  missed thin strips (the verges, a rusty top edge): measure the profile's range.
- Re-preparing changed 66 of FK's 166 answers and 41 of BO's 202. `ai_tex.py` skips a job whose `done.json`
  still matches, so delete those of the changed ones, run them (`--only`), then compose and build.
- `band_audit.py <work dir>` (FK's tools) lists the tiling answers whose composed albedo lost its source's
  bands. On the earlier remasters' builds of 2026-11-22: gm_mallparking 9 of 44, gm_csgoagency 17 of 42,
  cmdr_office_summer 9 of 41, gm_stelliferous 4 of 21 (two of them near-flat panels kept by eye).
- Those four builds keep their moved bands. Asked to re-prepare them, the user chose on 2026-11-26 to have this skill
  updated instead ("Do not rebuild"). Their pipelines still have the old step and neither `keep_dat.py` nor
  `band_audit.py`: take a new map's `oai_tex.py` from any pipeline since gm_fork's, never from them. Their raw answers
  are safe to reuse (`--plan --reuse` copies a kept answer's `albedo.png` and this map's `--prepare` makes the final);
  their `work/ai` is not (the next entry). To mend one of them when it is next rebuilt: port `banded_axes`,
  `offset_blend(img, roll=...)`, `seamless(..., axes=...)` and their use in `prepare()`; re-run stage 1 for its tiling
  jobs, since its `work/ai` holds the second pass; keep that colour in `work/ai_dat` as copies; hash every
  `work/oai/full/*/final.png`, run `--prepare` and list the finals that changed; delete their `done.json`, run them
  (`ai_tex.py ..\work\jobs_oai.json --only <names>`), then `compose.py --force --only` and `build_mod.py`; audit, tour,
  and pack again.

**The kept first pass and other remasters' results written over through hard links** (FK, BO; found 2026-11-26)
- Symptom: on gm_fork and gm_boreas every tiling answer's kept first pass, `work/ai_dat/<name>/albedo.png`, is byte
  for byte its second pass (84 of 84 and 53 of 53), so a re-prepare there would blend each answer's edges with its
  own earlier result, not with the local upscale. And 18 folders of other remasters' `work/ai` hold maps written
  after their own `done.json`, during FK's and BO's second passes on 2026-11-22: gm_mallparking 2,
  cmdr_office_summer 1, gm_stelliferous 1 and gm_fork 14 (by BO). The six compared are byte for byte FK's or BO's
  second pass; gm_stelliferous's `metalhull010b`, a first-pass job there, holds BO's OpenAI colour.
- Cause: `keep_dat.py` and `seed_ai.py` hard-link, and a hard link is one file under two names. `ai_tex.py` writes
  its maps with Pillow's `Image.save` and numpy's `np.save`, which open the existing file and write into it, so
  every name of it changes (tested 2026-11-26: a save over one name changed the other). So the second pass wrote
  over the kept first pass, and the second pass of a seeded job wrote into the donor's folder.
- And `seed_ai.py` matches a donor's result by size, tiling, upscaler, maps and detail bake, not by where its colour
  came from: a donor folder that the donor's second pass wrote (its `done.json` names an `oai/.../final.png` and has
  `albedo_from`) seeds a first-pass job with the donor's OpenAI colour, moved bands included when the donor is one
  of the four above. `band_audit.py` reads only this map's own answers and does not see it.
- Fixed in the pipelines: `keep_dat.py` copies its files from Garry's Mall 2's on, `seed_ai.py` copies them and skips a
  donor folder whose `done.json` has `albedo_from` from gm_flux2's on. In a copy of an older pipeline change both
  (`shutil.copyfile`). Before a second pass, no file under `work/ai` or `work/ai_dat` may have a link count over 1
  (`os.stat(path).st_nlink`; on 2026-11-26 every count in FK's, BO's and Half-Life 2 PBR RTX's `work/ai` was 1). Before
  gm_fork or gm_boreas is re-prepared, re-run stage 1 for its tiling jobs. Before one of the four remasters with written
  folders is rebuilt, find the folders whose maps are newer than their `done.json` and delete that `done.json`, so
  `ai_tex.py` makes them again from the map's own input.

**The local AI beside OpenAI** (GM)
- With 785 OpenAI colours kept (11 by eye), the first local pass only needs the textures OpenAI does not answer or
  refused, and for the tiling ones it answered a DAT upscale without maps (`--prepare`'s seam band, `keep_dat.py`):
  the props it answered skip it, and the second pass makes their maps from the new colour. Run the seam upscales
  first, then prepare, then one pass over every texture's final job.
- Parallax height maps were a third of the local AI's time; on wallpaper, plaster and ceiling tiles their relief is
  invisible (AH), and below 0.01 % of the faces a store's corner each: height maps only for the rest
  (`tex_jobs.py` `NO_PARALLAX`, `HEIGHT_MIN_SHARE`; `compose.py` leaves the others flat).

**Windows turned black, and the score passed them** (FX, 2026-12-08)
- Two building facades came back with their curtained windows as black panes; the layout score accepted them (the
  windows stayed in place). `band_audit.py`'s sheet showed it: put each listed texture's source and composed albedo
  side by side, tiled 2x2, before the tour. Refused by eye, their first pass run again.
- What not to send on a map of many styles (97 of 129 planned sent, $7.47): planet maps, flat solid-colour tiles,
  alpha cut-out plants, artwork and lettering, stylised toy textures, dev textures; 16 px Minecraft blocks stay as
  drawn (pixel art turns to mush in any upscaler).

## Lights and sky

**The colour of each place, measured like its brightness** (BM, 2026-12-23)
- Light adds up linearly per colour channel through every bounce, so a view k times too yellow is put right by lights k times
  less yellow. `calib_tint.py` takes each camera's unclipped mean colour from the original's frame and the remaster's (both
  brought back through the grade's saturation) and `gen_lights.py` multiplies the lights of that place by the ratio, the
  luminance left alone. Halls of yellow wallpaper need it most: under path tracing the mapper's yellow (255 247 163) loses
  its blue at every bounce, where VRAD's lightmaps stayed cream.

**A light without a fixture, 8 times weaker than the lamp beside it** (BM, 2026-12-23)
- Symptom: green and red spots at two doorways gone beside the ceiling lamps, though in the light list.
- Cause: `lights_style.json`'s `spots.scale` 0.005 and `points.scale` 0.004, by eye since gm_fork. A troffer of flux F gives
  F/pi along its axis, a sphere F/(4 pi) every way: at `ref_brightness` 100 the same entity needs 4/100 = 0.04. Now 0.03 and
  0.025. The entity's colour also carries its strength (VRAD: linear colour times brightness): `82 12 5` is a dim light.
- A spot that falls off linearly is matched at the surface it lights when that is over 400 units away: two red spots over a
  yard, matched at 200 units, were 7 and 25 times too weak on the ground.

**White lenses wash out coloured and dim rooms** (BM, 2026-12-23)
- A ceiling lamp's emissive lens at 16 gives as much light as its own rect light at 22, and white: a hall under green lights of
  brightness 30 came out yellow-white. Lenses at 8, the mapper's colour at 0.9 of the lamp's (whole when strong), and strongly
  coloured lamps four times stronger with the place's exposure taking it back.

**A game's light rig converted for VRAD: rebuild it from the rig** (OD, 2026-12-16)
- The map's 764 light entities were 211 lights of the game's rig (each moved 6-8 units off its fitting) and 553
  stand-ins at the glowing panels. VRAD's brightness was capped at 95 for 62 of 119 lights, and the rig's lights
  switched off in the game (dimmer 0) were converted at full strength. Matched within 12 units, each rig light was
  rebuilt from the rig: its intensity times its dimmer, the off ones dropped, its colour without the colour
  temperature (multiplied in, the 2500 K lights turned the white corridors orange), and a light that falls off
  linearly to its range matched to an inverse-square one at half the range.

**A map's own copy of a skybox, drawn as a cube of pictures** (GM, 2026-12-02)
- Symptom: the parking lot night-dark at noon, in stock and in the remaster: a black sky with dark arcs, no sun
  shadows, though `nativeloader_sky_status` said 14:00, the sun 60 degrees high, clear weather, the physical sky.
  Looking straight up showed a cube's edges and a grey disc (the skybox's painted sun).
- Cause: the map packs its own `skybox/italy*` textures (other bytes than Counter-Strike's), so no conf list knows
  their hashes, and gmRTX's categoriser logged `Sky: 0`. Remix drew the 2D skybox as geometry around the camera: a
  closed cube no sunlight enters. Ruled out first: the weather, the clock, the true-scale skybox (removed: as dark),
  the engine's 3D sky (`r_3dsky` was 0), the map's rain, the RTX fixes' 2D sky renderer (only with the world draw
  patched out), the Enhanced sky (as dark).
- Fix: the add-on marks the six skybox textures as Remix sky (`hashes.sky`, category bit `1 << 2`). Check a map's
  `skyname` textures against the deployed conf's `rtx.skyBoxTextures` and the categoriser's console line, and look
  straight up outdoors at noon.
- A category set and removed again in one session kept its effect: the stock tour shot after the test showed the
  fixed sky. Shoot the stock comparison before changing categories live.

**A map's particle rain** (GM)
- Five `func_precipitation` volumes (type 4, particle rain) drew as thick glowing white sticks, by day and night. The
  add-on removes them; the player's weather brings Remix's own rain.

**Concentric lens patches** (GM)
- The recessed downlight `props/cs_office/light_inset` (594 on the map) has a lens disc and three rings: the "split"
  shape made four stacked rects per lamp. Patches centred on one spot are one rect now, their output summed: 4,401
  lights became 2,601 at the same total output.

**Fixture colours from the mapper's light entities** (AG, 2026-11-19)
- Symptom: offices and toilets peach; the walls white in the map are salmon under the remaster.
- Cause: the inherited downlights at 3000 K. Agency's 321 light entities are all a cool white
  (`_light` 227 238 238).
- Fix: read the light entities' colours before choosing kelvins: troffers, panels and strips 4500 K,
  downlights 4000 K, warm only for sconces (3000 K) and lamps (2900 K).

**Light calibration 10x too dim; entity brightness up to 75000** (BR, 2026-10-27)
- Calibrate from flux, compress above a knee (1000), cap radiance (2000, growing the radius instead).

**Switched-off strip lights still glowing** (BM, 2026-11-09)
- The store's hanging strip lights swap to "off" models when its breaker or the flicker switches them,
  and both use one texture: `light_shop2_off` is `light_shop2` without `$selfillum`. A glowing replacement
  for the texture made the off models glow. Fix: the server sets an add-on material on the off models
  (`Entity:SetMaterial`, networked); its tag texture (the same pixels as BGRA8888) has its own hash and a
  dark replacement (`overrides.json` "from" the lit material, emission off).

**Following the map's light switches** (BM, 2026-11-09)
- Named light entities stay on the server, and `CLight::TurnOff` sets the "start off" spawn flag, `TurnOn`
  clears it: the server reads `HasSpawnFlags(1)` per name (an `AcceptInput` hook for TurnOn/TurnOff/Toggle,
  and a 1 s poll), networks one `SetGlobal2Bool` per group and bumps a version int; the client switches the
  group's API lights when the version changes (the flicker shows). Generated lights record their group
  from the targetname of the fixture's prop or brush or of the light entity they took their colour from.

**Pole lights lit nothing** (BM, 2026-11-09)
- A sphere light inside a closed lamp head is shadowed by the housing: hang it just under the head, spot
  shaped downwards. The emitting area must come from the radius actually used (a lamp post's bounding
  radius of 180 units, clamped to 8 for the light, still set its radiance: 0.3 instead of about 400). A
  parking-lot pole 10 m up needs street-light flux (15 troffers), not 3.

**Batched troffer models gave no panels** (BR, 2026-10-27)
- Prop-combined lamp models cannot be split by vertex proximity; split them by VTX triangle connectivity.

**Spots pointed the wrong way; uplights missing** (MH, PR)
- A light entity's `pitch` is an elevation (-90 points down), the opposite of a camera pitch. The garden
  uplights were `light_inset` props set into the ground pointing up: a separate "uplight" kind.

**The sun blew the scene out** (MH, 2026-10-27)
- Radiance 2200 on a distant light; a distant light's radiance is what a white surface facing it shows (about
  4-5).

**The physical sky gave no sun shadows** (MH, 2026-10-27)
- Its default clouds (coverage 0.85 with voxel shadows) hid the sun. Coverage 0.27, `cloudShadowStrength 0`,
  `cloudVoxelShadowsEnable False`. Don't add a second sun: the atmosphere makes its own.

**A region box boosted the wrong room** (BR, 2026-10-27)
- The cistern's box also covered the grey rooms' point lights. Check region boxes in game with traces.

**Hall panels read grey** (PR, 2026-10-26)
- Smaller and brighter: 64 x 160 units, radiance and emission 18.

**A white ellipse and a dark ring on the horizon** (L3, 2026-11-08)
- The 3D skybox room (`sky_camera`) is drawn at its real position, and under the physical sky Remix shows
  its props as geometry. Scope `r_3dsky 0`, and on the server hide the room's props (`SetNoDraw`) at
  `InitPostEntity` and `PostCleanupMap`: gmRTX's `r_novis 1` still draws them.

**Flat cards of fake light shafts** (L3, 2026-11-08)
- A `vol_lightmask` model painted shafts into the air. Hide its texture hash; the volumetrics make real ones.

**No sunlit haze** (L3, 2026-11-08)
- The physical sky's sun does not light the froxel volumetrics. A dim distant light along the sun's direction
  does (radiance 0.2, `volumetricRadianceScale` 10). Raise `rtx.volumetrics.froxelMaxDistanceMeters` from 20
  to what the space needs (45 m on the island), with `froxelGridResolutionScale` 4.

**Night lights too costly as rects** (L3, 2026-11-08)
- 17 rect lights under a gallery ceiling cost 7-11 ms at night; 8 shaped spheres (a cone of 72 degrees, hung
  under the ceiling) gave the look for about 4 ms. Fade night lights by the sun's elevation (on below 3
  degrees, full at -6) and recreate them only when the level changes by more than 2 %.

**The addon's sky ignored** (L3, 2026-11-08)
- With the native loader's `nativeloader_sky_follow_map 0` (time passing, its own weather: the user's field
  setting) the companion owns sun, clouds and fog. Answer `NativeLoaderSkyOwner` only when it follows the
  map; otherwise read its sun (wrap `RemixConfig.SetConfigVariable` for `rtx.atmosphere.sunElevation` and
  `sunRotation` while the map is loaded) and fade the night lights and haze by it. Tests that need the
  addon's own sky set `follow_map 1` before the map loads and put it back.

**A slab of terrain floating over the parking lot; the horizon empty** (BM, 2026-11-09)
- gmRTX's whole-map drawing (`r_novis 1`) draws the 3D skybox room as world geometry at its real place, 2000 units over
  the lot. Visibility by the PAS removes it (the room is in no PAS of the playable map), on the x86-64 branch's engine
  ("The PAS on the public branch's engine").
- The map turns its 3D skybox on at spawn, but Remix cannot draw Source's second camera pass (`r_3dsky 0`),
  so the lot lost its hills, mountains and town. `gen_skybox.py` puts the room's contents where they
  appear: world = 16 x (skybox point - sky camera); props at their `modelscale` x 16 (skybox props carry
  0.0625, so they become life size); displacements decoded from the dispinfo (176-byte records) and
  dispvert (5 floats) lumps, the base quad starting at the corner nearest the start position. The room also
  models the playable area in low detail (its pavement 1 unit over the real lot): leave out everything
  over the real outdoor footprint, and draw the rest only while the camera is outdoors, where the levels
  that share those coordinates are not drawn. Props baked into one static mesh per material
  (`util.GetModelMeshes`) keep it to a few dozen draws.

**A station in orbit under the map's own skybox** (ST, 2026-11-20)
- The companion's physical atmosphere put the station under a blue daytime sky. `rtx.skyMode 0` draws the map's
  skybox (black space, the planet's limb and clouds below); the add-on adds the sun as an API distant light
  from the mapper's `light_environment` (8 degrees over the limb: long, hard light through the halls).
- The game draws the HDR skybox at `mat_hdr_level 2` (BGRA8888 with the alpha a scale); Remix shows its raw
  RGB, far bluer than the map looks (blue 204 against 132 on average). The mod gives the six faces the LDR
  faces upscaled four times, under both hashes.
- At first the add-on owned the sky only if "Follow the map's sun" (`nativeloader_sky_follow_map 1`) was set
  when the map started (ADR 0105): unticked, the user's own setting, the companion's pale daytime sky stood over
  grey ground haze around the station. The user chose to keep the orbit sky ("Yes, keep orbit sky"), so the
  companion gained a fixed sky (ADR 0248): the add-on answers `NativeLoaderSkyFixed` with `true` and
  `NativeLoaderSkyOwner` from its load (the companion decides at `InitPostEntity`, before the add-on's start 3 s
  later), and keeps its sky and API sun while `NATIVELOADER_SKY.takenOver()` is false. A sky or weather setting
  changed in the session hands the sky to the companion until the next map start, and the add-on drops its API
  sun within half a second.
- `rtx.atmosphere.altitude` does nothing: this runtime has no such option (`rtx_atmosphere.h`: retired 2026-07-17), so
  `RemixConfig` answers `false`.
- Since the native loader's ADR 0249 (2026-11-20) the player chooses which sky shows: RTX Remix > Sky and weather's This
  map list, remembered per map, and, for a player who switched it on (off by default, ADR 0253), a chat line at the
  map's start ("This map shows the sky of gm_stelliferous RTX. For the RTX sky: ..."); `takenOver()` is also true once
  the player chose another sky for the map. A remaster whose sky is a picture with no API sun can ship a sky file
  instead of Lua (`data_static/nativeloader/sky/<map>/`). The map's 3D skybox shows under the companion's "map's own
  sky" only at scale 16 (gm_stelliferous's is 64, and empty).

**A parking garage with standing water** (MP = gm_mallparking, 2026-11-21)
- The puddle floor's alpha is its specular mask ($basealphaenvmapmask), and it is dark where the water stands:
  the author drew the dry concrete white and the puddles and a wet band black. Read a mask by eye before using it.
  `compose.py`'s `puddle` key (`{"rough", "lo", "hi", "invert", "darken", "flat"}`) makes the masked parts water:
  roughness to a near mirror (0.05), the concrete 10 % darker, relief and parallax flattened, with a soft rim.
  `envmask` alone lowers roughness by at most 60 % (concrete's 0.66 to 0.26), not to water.
- Names fool the generic rules: "street" contains "tree" (the street electrical boxes became foliage), "hose"
  made a fire-hose cabinet rubber, "water" took the water heater out of the AI stage, "door" made a steel roll-up
  door wood. Put map rules first and read the class report's small classes.
- Lit and dark lamps: check whether the lit material has a texture of its own before making a dark tag. HL2's
  fluorescent fixtures use prison_objects004_on (lit, with the glow mask) and prison_objects004 (dark): separate
  hashes, no tag needed. The skin decides which one a placed fixture shows (27 of 220 left dark).
- Light levels follow the fixture spacing: at the office's levels this garage (fixtures 5 to 16 m apart, 373
  light entities) came out at a tenth of stock's brightness, pools of light under black ceilings. Measure the
  tour's mean luminance against the stock shots per camera (auto-exposure compresses it: x8 on the lights gave
  the median camera 0.10 to 0.61 of stock at the same six, the bright store and tunnel unchanged); the shipped
  style is x8 (1.16 of stock on the median of 31). Drawing the whole map with every light on (`mprtx_vis all`)
  cost 25-30 % more frame time for the same brightness: the dark bays were dim lights, not missing ones.
- `tools/stock.py on` does not bring gmRTX's light updater's lights back in a session that started with the
  remaster: the stock tour came out black. Shoot stock and time it in a session of its own, the remaster's
  junctions set aside.
- No soundscapes and no teleports: `survey.py stock 40` (cameras over the larger floor faces) gave 31 views across
  the garage, the mall, the service corridors and the roof, which became the tour cameras. Freeze the sky's
  clock for the tours (`nativeloader_sky_time_passes 0`): it ran from sunset to night during the first one.
- The user's own game was running (path tracing, 15 GB, 15 GB of commit memory free): the local AI stage waited
  until it closed (an AI batch beside a game once ended in VK_ERROR_DEVICE_LOST); OpenAI and CPU work went on.
- In the user's game 126 of the mod's 274 hashes (38 % of the map's area, 63 % of its prop instances) belong to
  folders that sort first (bigcity, the office, funkis, the Backrooms remasters): their versions show on this map,
  as the user chose for the office (no tag textures). Compare against every folder in the game the mod goes to,
  not only the PoC's (20 there).

**The 3D skybox at its true scale on an open map** (FK, BO, 2026-11-22)
- `gen_skybox.py` (a per-map CONFIG: the skybox room's box, the playable footprint left out) and `cl_skybox.lua` draw
  the 3D skybox where it appears from the map, under the RTX sky. A WorldVertexTransition material on a Lua mesh draws
  nothing under Remix, so the skybox's trees and houses floated over missing terrain. The blends are split between their
  two textures per triangle, each triangle split twice first ("split": FK's 1000-unit zig-zags became 250), or drawn
  whole in the texture most triangles favour ("dominant": BO's dark rock facets cut out of the snow read as angular
  patches on white peaks). The package's own renderers would draw the skybox (`rtx_3dsky` with `rtx_dpr_enable`,
  `rtx_mwr_enable`, `rtx_spr_enable`) but are off by default and change how the whole map is drawn. The module steps
  aside while the companion shows the map's own sky with its 3D skybox (`NATIVELOADER_SKY.mapSky().threeD`).
- Haze: the companion's weather presets set the volumetrics (fog, snow, clear air), so an open-air remaster sets
  no haze and no volumetric colour (zones without `haze`).

**The mapper's own falloff** (BO, 2026-11-22)
- Symptom: a hall flooded cyan by a small blue indicator lamp, while the halls' own lights left them at 0.14-0.21
  of stock's brightness.
- Cause: every light entity sets `_fifty_percent_distance` (d50: BO's 372 accent glows 28-32 units, its halls'
  lights 512; FK's too), and the generator took `_light`'s brightness alone.
- Fix: `gen_lights.py` scales a light's brightness by (d50 / 128)², from 1/64 to 16 (the inverse-square light as
  bright at d50), where the entities are read, so a fixture taking its level from the entity beside it gets it
  too; a fixture's level may range 0.25-16.

**Lamps closed around their light** (BO, 2026-11-22)
- Industrial lamps in their shades, dome lamps and bare bulbs inside opaque glowing glass: a sphere light at the
  model's centre lit nothing but the lens. A sphere fixture with `"below": True` puts a small light just under the
  lens (under the lowest point of the lens's middle). With the falloff above the halls went from 0.14 to 0.94 and
  1.25 of stock.

**Fixture colours beside sodium lights; street lamps by night** (FK, 2026-11-22)
- A fixture beside a strongly coloured light entity (FK's sodium-orange tunnel and bunker lights) took the
  entity's colour at 85 %: fluorescent tubes cast orange light under a white lens. `coloured_weight` per light
  kind (`lights_style.json`; 0.55 here). `desaturate` reaches only plain entity lights, and spares the strongly
  coloured ones by design.
- Street lamps placed as their `_off` model (FK's 38 lamppost03a_off): a `heads` fixture (a lamp under the head
  in model space) with `night_any_skin` and a kind with `night`, so they come on when the sun goes down.

**Black panels behind the windows** (AH, 2026-12-01)
- An indoor map without sky brushes closed every window with `tools/toolsblack_cheap` panels and faked daylight with
  an additive grey film on the panes (stock RTX: glowing white windows). With the panels left out (below, "Additive
  shine overlays"), rays through the clear glass reach the native loader's sky: daylight, the sun's patches on the
  floors and the night outside, on the player's clock.

**A map with no light entities** (VP, 2026-12-06)
- VRAD had stripped every light entity but the `light_environment`; the hall's lamps are three models (11 ceiling
  panels, 4 floods) and the pool's niches are only implied. A small generator places them (`gen_lights_vp.py`): a rect
  just under each panel's lens, a sphere shaped to a cone at each flood's lens tilted 28 degrees down, 7 underwater
  spots. The panels' recessed lens is dark grey in its 64 px sheet: an emissive mask in the lamp's colour, added to the
  composed material from `overrides.json`. Panels at 3500 K over a tan deck turned the hall orange by bounce (4000 K
  instead); underwater lamps at radiance 600 made the water milky (120).

**Saturated light entities in small rooms** (AA, AM, 2026-12-06)
- The apartment's mapper lit it with 50 point and 5 spot entities of brightness 2-10 in strong colours (green LED
  strips, blue and purple washes, an orange fire). `gen_lights.py`'s `desaturate` spares saturated colours by design
  (LED strips), and under path tracing each flooded its room: the living room orange, green and blue casts in the loft.
  `max_saturation` (0.6) pales an entity's colour toward white until its saturation is at most that; the fireplace's
  projected lamp got 0.75 (`projectors.max_saturation`) at a quarter of its level, and the fire's own light was halved
  by a region scale.
- Grids and rows of the same light (a 12-light ceiling grid, a 9-light strip): `merge` with a span (64 units) makes
  each group one sphere at its centre, the radius grown by the square root of its count; the pictures did not change
  (nor the cost, above).
- Inset lights at 3500 K and radiance 250 flooded the mall's shops orange; at 4000 K and 90 they light them as
  fixtures do.

**A city's windows lit only at night** (AA)
- The tower blocks around the apartment draw their windows with `$selfillum`: lit all day under RTX. Each facade has
  two tag textures (the same pixels, one texel's low bit changed: hashes of their own): a day tag whose material has
  no emission and a night tag with the composed emission from the `$selfillum` mask (`emit_selfillum` 4.0). The add-on
  binds one or the other with `Material:SetTexture` by the sun (`city.lua`, `UpdateCity`) and the original texture on
  unload (`gen_handmade.py`).

**A map's own starfield under path tracing** (FX, 2026-12-08)
- gm_flux2's sky is a galaxy skybox: its rooms float in space. Shown with a sky file (`"sky": "map"`) the dark starfield
  came out as coloured speckle (auto-exposure lifts a dark scene) and the rooms open to the void lost their sky light.
  The sky file stays, with `"default": false`: the RTX sky by default, the map's one choice away. A map sky needs the
  game's directional light, so the add-on must not set `rtx.ignoreGameDirectionalLights`.
- The test drivers freeze the companion's clock (`nativeloader_sky_hour`), which counts as the player's own sky
  setting: a map's default sky file is then "taken" and the RTX sky shows. Choose it with `nativeloader_sky_here <id>`
  and restart the map to see it in a test, then put the choice back (`nativeloader_sky_here auto`).
- Saturated light entities again: lifting the 0.6 cap did not bring back a room's mood that came from its textures and
  flooded the torch rooms gold. Keep the cap.

**A 3D skybox at another scale than 16** (GA, 2026-12-08)
- The windows showed Los Santos at night: a dome with a painted panorama (`gta5skysphere.mdl`) on an aerial plate in a
  3D skybox at scale 90. The native loader shows a map's 3D skybox at scale 16 only, so stock RTX put a daytime sky in
  the windows. `gen_skybox.py` reads the scale from the `sky_camera` (the dome lands 18,450 units round the
  apartments) and Garry's Mall 2's `cl_skybox.lua` draws it; the panorama is `$selfillum` in a skybox no light
  reaches, so it emits as Source shows it (`gen_unlit.py`'s `SELF_LIT`, at 0.6 after the original's frames).
- A dome that closes every direction keeps the RTX sky and its sun out; the add-on still answers
  `NativeLoaderSkyFixed`.

**A planet's effects in the 3D skybox are flat smears** (OD, 2026-12-16)
- Under the map's own sky (`rtx.skyMode 0`) the runtime rasterises the sky camera's draws of six vertices or fewer
  into the sky probe as skybox faces: a 3D skybox's additive effect quads (the planet's animated eruption) are such
  draws and lost their glow and depth. Draw them at their true place from the add-on (16 x their offset from the
  `sky_camera`, the model 16 times its size: where the skybox camera shows them, `gen_corona.py`, `skybox.lua`), hide
  the room's copies on the client, and only while the native loader shows the map's own sky
  (`NATIVELOADER_SKY.mapSky().shown == "own"`): under the RTX sky they would float among the clouds.

**Windows made of DepthWrite faces** (OD)
- Source draws a `DepthWrite` face as depth only, so the skybox shows through it and the rooms behind it are hidden;
  Remix drew five such windows as solid dark planes. Left out (`nodraw`), a window shows what is really behind it: the
  planet and its ships on the bridge side, the ship's own structure at the ring, where Source showed another planet.

## Mirrors, sprites and map clean-up

**Mirrors missing** (MH, 2026-10-27)
- gmRTX keeps `func_reflective_glass` out of the path traced picture (it deleted them until the renderer switch of
  2026-12). Redraw the quads from Lua with a tag texture, while tracing only: Vanilla (Source) shows the map's own.
  The mirrors' texture was also the cooktop's, so the tag keeps the cooktop black glass.

**Loading a save broke the frame** (MH, 2026-10-27)
- A same-map `gm_load` (and the spawn menu's clean-up) runs `game.CleanUpMap()`, which recreated the eight
  `func_reflective_glass`; their planar reflection pass took the walls and floors out of the Remix frame and
  cost about 30 % fps. A camera cut in that state hung the GPU (display driver reset, `VK_ERROR_DEVICE_LOST`).
- Fix in gmRTX (`d958da6` on the fork's `main`): remove the class whenever it is created; since the renderer switch it
  is kept from the players instead, on creation too. Any entity your addon removes or hides must be handled at
  `PostCleanupMap` and on creation too.

**Lua meshes invisible to Remix** (PR, 2026-10-26)
- Drawn in `PostDrawOpaqueRenderables`, whatever the settings; `PreDrawTranslucentRenderables` draws reach
  Remix.

**Crash on every map change** (PR, 2026-10-26)
- The addon changed a world material in the `ShutDown` hook; GMod ran the queued change after the material
  was freed. Leave map materials alone at unload.

**Remix API mesh and material calls crashed** (RTX Water, 2026-10-26)
- `CreateMesh`, `DestroyMesh`, `CreateMaterial`, `DestroyMaterial` from Lua race GMod's render thread; use
  `CreateMeshBatched` and persistent instances, or ordinary GMod meshes with tag textures.

**Sprites a map's logic drives** (ST)
- Of 378 glow sprites, only the secret sequence's (`secret_*`, shown by a `logic_relay`) are switched; the
  laser coils' 160 red glows, the solar array's and the doors' are static. The add-on removes all but
  `secret_*`, the ten `point_spotlight` beams and the three `env_projectedtexture` lamps (Remix cannot draw
  them; spot lights in their place from their FOV and colour).

**Additive shine overlays and solid-colour render targets** (AH, 2026-12-01)
- The tile and wood floors carry copies of themselves as `propper` models with a black `$additive` base and a phong
  bump: Source's way to add shine. gmRTX draws every solid-colour texture as a render target of each material's own
  (`rtx_solidcolor_<material>_rt`: its own live hash, the same in every session there, but not across builds of the game
  or the RTX package: VP), and Remix made the overlays emissive decals: the kitchen and a bathroom glowed mint. Left out
  (IGNORE) by material name, resolved in game with `RemixMaterial.GetAllTextureHashes` once the material has drawn
  (`hashes.hideMaterials`), the live hashes listed as a fallback.

**`Entity:GetName` is server-side** (GM)
- The client's sprite hiding called it to spare the secrets' sprites, and the add-on's start stopped at the first
  sprite: clients cannot read targetnames. The server marks the sprites it keeps (`SetNWBool`), the client skips them.

**A prop the map's author put in the wrong place: move it in the compiled map** (OD, 2026-12-16)
- Symptom: a monitor, a keyboard, cups and papers at desk height with nothing under them, beside a chair (the user
  found it on a Workshop shot), while the reception's front circle had a desk the game does not have there.
- Why: the desk is not in the game's static scene but an interactive the game spawns from its entity registry
  (`WorldEntityRegistry.json`: `int_system_spaceship_guest_terminal`); the map's author put its model on a neighbouring
  entry's spot (the visit portal). When static items float, look the place up in the registry: their height names the
  surface they stood on.
- Without rebuilding the map (its author's pipeline was hours of passes), in the compiled BSP:
  - GMod's static prop lump (`sprp` v10) has 72-byte entries: origin, angles, model, first leaf and count, solid at
    +30, the flags a uint32 at +64 (the byte at +31 is padding). The leaves need no change while the new place is in
    the prop's leaf.
  - A solid static prop (6) collides from its model's `.phy`: build the model again with `$collisionmodel` and
    `$concave`, one closed piece per arm, every corner one vertex record (one normal). With per-face normals
    StudioMDL sees flat pieces ("Error with convex elements ... building single convex") and wraps the whole shape in
    one hull. The visual files come out byte-identical apart from their checksums.
  - The old collision (a `func_detail` box): its brush's planes, when no other side or node uses them, and its ledge in
    PHYSCOLLIDE, which VBSP tags with the brush index (the ledge's second int), both moved into the solid floor under it.
  - The pak's zip offsets count from the lump: rebuild it with every member copied raw, the model's files replaced and
    the prop's baked `sp_<n>.vhv` dropped (baked at the old place; flag 0x40 lights it at run time).
  - The `.nav` takes the new BSP size at offset 12; the `.ain` stays valid while the map revision stays. Check that
    every other byte is identical, then trace and drop a prop at both places in game. The tools are in the
    remaster's own branch (`tools/desk/`).

## Driving the game

**A test copy that shows the wrong sky** (BM, 2026-12-23)
- The map's weather changed nothing, even cirrus off: the PoC keeps `nativeloader_sky_enhanced 0` saved, players have the
  Enhanced sky. `nativeloader_sky_status` names the renderer. Switch it on when the session opens, before any shot.

**Props gone in the second tour: the player was dead** (BM, 2026-12-23)
- A hazard of the map killed the test player on the way through 84 cameras; a dead player gets no props from the server.
  `game.place_player` now spawns the player again when needed and gives god mode.

**Tours and frame times without the props the server never sent** (OF, 2026-11-20)
- Symptom: a room's computers, chairs and bins in one tour and gone in the next; the remaster's frame times
  a little better than they should be.
- Cause: `tour.py` and `perf.py` held the camera (`RTXAgent.View`) while the player stayed in the spawn room.
  The server sends entities (physics props) by the player's vis area, here its PAS, so rooms far from the
  player had no props; stock mode transmits the whole map (its novis), so a stock-against-remaster pair
  compared different scenes.
- Fix: `game.place_player(pos)` moves the noclipping player to each camera (server Lua) before the view is
  held; tours and frame-time runs made before it (gm_csgoagency's, whose props are mostly static) are worth
  checking against a placed run.

**Stock shots that kept the remaster's materials** (AG, 2026-11-19)
- Symptom: none in the pictures; the console said `SetConfigVariable: 'rtx.enableReplacementMaterials'
  refused (Lua may not set this option)`.
- Cause: since 2026-11-16 the RTX package's `RemixConfig` allowlist refuses that option from Lua, so
  `stock.py` switched the lights and settings to stock and left every material replacement on. The first
  stock tour and stock frame times measured a half-stock map.
- Fix: stock mode rewrites the mod's `mod.usda` without its sublayers (the runtime reloads it when its
  timestamp changes) and puts it back after. After any `RemixConfig` call, read the console for "refused".

**A script could have killed another session's game** (PR, 2026-10-26)
- `game.py` and `restart.py` matched any `gmod.exe`; a peer ran a vanilla GMod beside it. They now check the
  executable path of the configured install. Never stop a game you did not start.

**Settings not readable** (PR, 2026-10-26)
- `RemixConfig.GetConfigVariable` returns the `rtx.conf` value, not the live one; the addons re-apply their
  options three times in the first minute and restore from `rtx.conf` or their defaults. For an option
  `rtx.conf` does not set it returns an empty string: a test that switches such an option off must put
  back the known default itself (L3 left `rtx.subsurface.enableThinOpaque` off once, 2026-11-09).

**Lua autorefresh** (PR, 2026-10-26)
- Editing an installed addon's file re-runs it (repeated `created` lines); hook closures can keep the old
  code. Reload with `include` and restart the addon. New Lua files are not on the cached Lua path until a
  restart (blood, 2026-10-27).

**`IsValid(game.GetWorld())` is false on the client** (PR, 2026-10-26)
- Test the world entity directly.

**HUD in the shots** (MH, 2026-10-27)
- The toolgun's panel ignores `cl_drawhud`: switch to `weapon_physgun` for tours.

**`VK_ERROR_DEVICE_LOST` with the AI stage running** (BM, 2026-11-09)
- The game lost its device at a sky change while `ai_tex.py` ran on the same GPU (as on Backrooms). Keep
  the game closed during the AI stage and the DDS encodes (NVTT also uses the GPU, and starves the AI
  stage); the user also wants idle games closed. Pause the AI stage by stopping its process (a finished job
  keeps its `done.json`; the rest resume) when a game session is needed.

**One map over 4 GB: keep what shows** (BM, 2026-11-09)
- The user asked for one package under 4 GB; the mod was 8.7 GB (2,349 DDS). Every DDS holds its own mips,
  so leaving out top levels costs nothing but resolution: packed files decode to the source's own mip
  (mean difference 0-3 of 255 against a box downscale).
- `fit_map_mod.py` (workshop-content-pack) reached 3.92 GB by cutting all 29 world textures above 2048 to
  2048, the halls' wallpaper, carpet and ceilings included; with those kept it had to halve all 566 prop
  normal maps. It ranks props by placements, so a door knob placed 28 times outranks a bed placed once.
- The fork's `pack_mod.py` instead keeps the 22 surfaces covering at least 0.2 % of the map (and pictures
  whose own source is 2048 or more) at 4096, other world textures at 2048 or 1024 by share, and sizes props
  by texel density over their model's bounding box from the `.mdl` header (6.25 texels per unit fitted),
  never below the game's own texture; roughness, metallic, height, emission and subsurface one size below
  their albedo. Flat maps kept as tails would have freed only 23 MB at those sizes.
- Name the packed mod apart from the full build (`gm_brmovie_complete_rtx_pack`): a package takes over the
  files at its paths, so under the full build's name it would replace the user's hand-placed 8.7 GB build
  with the cut one. `nlctl apply` into a scratch game holding both: the mod added, the identical add-on
  adopted, the full build untouched; `uninstall` left the full build and the add-on. An add-on file a later
  version of the package replaced is the package's from then on and leaves with it (`deploy.py` puts it back).
- In the game (PoC, 4K, the package deployed by the loader, the full build moved out of `rtx-remix\mods`):
  against the full build's views of an earlier session, a median difference of 1.77 of 255 and 97.6 % of
  the fine detail; two package sessions against each other 1.25 and 100.5 %, but up to 7 % apart on one
  view. Texture streaming in a freshly loaded map moves single views that much: compare sessions of the
  same age, or shoot each view after the map has been up a while.

**A map that switches `r_3dsky` on** (BM, 2026-11-10)
- Symptom: at the map's load the RTX fixes showed "You have enabled r_3dsky which may cause rendering
  issues..." (`cl_rtx_settings.lua`, a change callback on `r_3dsky`, unless `rtx_show_3dsky_warning 0`); the
  add-on's scoped settings logged `r_3dsky 1 -> 0` and put the 1 back when the map unloaded.
- Cause: a `lua_run` named `lua_skyboxon` (`RunConsoleCommand('r_3dsky', '1')`) with spawn flag 1, which
  GMod's `lua_run` runs in `Initialize`, as it spawns, before any input; a `logic_auto` and a button fire
  it again. An `AcceptInput` hook cannot stop the spawn-time run.
- Fix: the add-on's server replaces the entity's code before it spawns, in `EntityKeyValue` (it runs before
  the entity's own `KeyValue`): `r_3dsky` stays 0, no dialog. Look for `r_3dsky`, `mat_` and `r_` commands in
  a map's `lua_run`, `point_clientcommand` and `point_servercommand` entities when extracting it.

**The console stops answering** (BR, MH)
- During a map load, gmRTX's model reloads, Light2RTX processing or a lost device. Wait once; if the device is
  lost, the game must be closed (with permission). Running the AI batch beside the game caused one
  `VK_ERROR_DEVICE_LOST`.

**Another session needs the PoC** (L3, 2026-11-08)
- Sessions share the PoC through a lock file (`out\r10\poc.lock` in this repository's main checkout, owner
  and start time inside). When a peer asks, hand it over at a natural pause, quit your game with the
  field's config put back, and wait for the lock to come back; AI and DDS work can go on meanwhile.

**Script text corrupted by the shell** (all)
- Heredocs turned `\b` in a regex into a backspace and `\n` in a Lua string into a newline (an autorun syntax
  error, a NUL byte). Write scripts and patches with the file-writing tool, not inline shell text.

**The engine's screenshot ends the session** (ST, 2026-11-20)
- Symptom: in five stock sessions launched in the foreground, the first `jpeg` ended the game within seconds:
  "CMatRenderContext::PopRenderTargetAndViewport: about to underflow!", the screenshot written, then an access violation
  in `vphysics.dll` (+0xab7a0, under server.dll's physics frame) or the Engine Error "CUtlStack::EnsureCapacity ran out
  of memory!". The console had "PushMatrix underflow?" and "CMatRenderContextBase::PopMatrix: Underflow!" about 15
  times a second from the map's first frames (the office and Agency sessions: none in hundreds of shots). Since ADR 0292
  (2026-12-01) the RTX package's engine guard refuses the matrix pop that empties the stack, the cause of that Engine
  Error; `jpeg` was not tried again on this map.
- Not gmRTX's light updater (removed: the crash stayed), not physics (`phys_timescale 0`: stayed), not the
  water's reflection (already off). A stock session whose runner was started hidden (PowerShell
  `Start-Process -WindowStyle Hidden`) had no underflow at all, and with the remaster's add-on a foreground
  session had none and took two engine screenshots: which of its start-up changes avoids it was not narrowed.
- The tools capture the window (`PrintWindow` with `PW_RENDERFULLCONTENT`; make the process DPI-aware first, or
  the capture is the window's top-left quarter at 200 % scaling). `STRTX_CAPTURE=jpeg` brings the command back.

**An overlay's FPS counter in every window capture** (MP, 2026-11-21)
- Symptom: a green "180 FPS" in the top-right corner, 65 x 26 px at 4K, in every window capture of the
  gm_mallparking sessions: the 31 tour shots, the gallery and the stock pairs too. Nobody saw it until the
  Workshop screenshots.
- Cause: Steam's overlay (`gameoverlayrenderer64.dll`) and NVIDIA's (`nvspcap64.dll`) are loaded into the game
  and draw into its frame before it is presented; `PrintWindow` captures what is presented, while the engine's
  `jpeg` reads the frame before them. The counter is the user's setting: leave it.
- Fix: `workshop_shots.py export` finds it (green-dominant pixels in the corner) and paints it out: the box
  filled from the pixels around it (Laplace) plus the grain of the patch below it, clipped. Grain taken from
  the patch to its left carried a panel joint into the fill on a bright tunnel wall. Evidence shots keep it.
- False positives (FA, 2026-12-16): captures without a counter had green palm fronds or a green stripe in the corner,
  which passed for one and were smeared, a patch across the fronds. Look at the corner first; `export --no-overlay`
  leaves it as captured.

**Five `gmod.exe` for one game** (MP, 2026-11-21)
- A PoC session shows five `gmod.exe` (`gmod_win64.exe` on the public build): the game and its four Chromium helpers
  (`--type=renderer` three times, `--type=utility` once), each with the game as its parent. Check the parent before you
  count games or end one.

**A rebuilt mod not loaded by the running game** (FK, BO, 2026-11-22)
- `build_mod.py` rewrites `mod.usda` atomically for a hot reload, yet the running sessions kept the old
  materials (several rebuilds on both maps); a restart loaded the new ones. Restart before judging a material
  change, and before the tour that documents it.

**Device losses with nothing else on the GPU** (FK, BO, 2026-11-22)
- Two `VK_ERROR_DEVICE_LOST` in about 3.5 hours of 4K sessions (Windows logged nvlddmkm event 153 each time; the
  one before was two days earlier), in an idle game, first on gm_boreas, then on gm_fork, with no AI stage, encode
  or other game running. Opacity-micromap "Out of memory budget" lines (requests up to 328 MB) came shortly
  before both, but also in sessions that ran on without a loss; the cause is not established. The session ends
  with the Remix GPU-crash exit (0x60D0DEAD): read the session's `remix-dxvk.log` tail and the System log, then
  relaunch.

**Session traps on Atmospheric House** (AH, 2026-12-01)
- `deploy.py` installs real files, so `stock.py` switches the game's copy of `mod.usda` (it switched the checkout's:
  the "stock" shots were the remaster). Rewriting `materials.usda` and touching `mod.usda` did not change a material
  in the running game; restart to see one.
- Another session had uninstalled the PoC's loader (no `bin\win64\winmm.dll` and `wsock32.dll`, no
  `native-loader\config.json`): the session ran without RTX (300 FPS, no Remix globals, the add-on's "Remix API ... not
  available"). Check both before a session; `poc_session.py install --allow-workshop 3829070317` from the main checkout,
  whose `out\build` holds the loader.
- With `--change-map` the first "Clientside Lua startup!" is gm_construct's: wait for `game.GetMap()` and the
  add-on's start before driving the session.
- A small map without soundscapes or cubemaps: its AI nodes (`info_node`) are the floor plan for cameras
  (`survey.py` found one floor face in the whole house). `tour.py` takes a view's `hour` (the native loader's sky).

**The AI guard, other agents' tests and the shared PoC** (GM, 2026-12-02)
- The guard that pauses the local AI while a game runs saw other agents' loader tests: their hosts are `gmod.exe`
  copies under `out\` folders that start and end every few seconds. Count a `gmod.exe` only outside `out\`, ignore one
  whose path cannot be read (it has exited), and stop the AI by its process tree (the venv's `python.exe` is a launcher
  with the worker as its child).
- Another agent's PoC runner took no lock and launched seconds after each of this session's games closed: check for a
  running game in its own command before launching (the main checkout's `poc_session.py` refuses anyway: "a game from
  this install is already running"), keep game sessions few and short while the local AI has work, and plan them in
  the other agent's gaps.

**The test copy's loader config** (VP, 2026-12-06)
- `poc_session.py install` stops without a Release bootstrap built in the main checkout ("Build the Release bootstrap
  first"); with the loader already in the PoC, its `config` step writes only `native-loader/config.json`. The config
  held another agent's local RTX package build: back it up, test against the published package (`--allow-workshop
  3829070317`) and put it back byte for byte (compare the SHA-256).
- `poc_session.py run` moves the earlier `console.log` aside: a session's log starts at offset 0.
- Game sessions run on a hidden desktop (`tools/lib/hidden_desktop.py --desktop <name>`); every driver that sends
  console text or captures the window runs through the same launcher with the same desktop name, since window messages
  and window searches do not cross desktops.

**Map changes, black frames and PowerShell lists** (AM, AA, 2026-12-06)
- `RunConsoleCommand("map", ...)` is refused from Lua: change map through the console (`game.console("map ...")`). A
  second map in the same game saves a launch.
- A stock tour may draw a truly black frame (the apartment's bathroom: no light reaches it). `game.py`'s window capture
  fell back to a screen grab for a frame darker than 8, and a hidden desktop has no screen: "screen grab failed", and
  the tour stopped. The capture now keeps the black frame.
- In PowerShell `$list = @() | Where-Object {...}` is `$null`, and adding strings to `$null` concatenates them: the
  OpenAI driver sent one request whose argument was every name. Start a list with `$list = @()` alone.
- The mall's first start in a fresh game spent 8.7 s in the add-on's start timer; the next loads, the apartment's first
  start and the package's took 26-80 ms. The add-ons log their start in parts (`[ABMRTX] started (ms: tags, settings,
  categories, lights, zone)`), so a slow first start names its step.

**Interiors inside an outdoor map** (CA, 2026-12-06)
- `survey.py` spreads its spots over the map's floor faces, one per 512-unit cell: on a map that is mostly yard and road
  it put none inside the apartment. `--box` (here from the light entities' extent) surveys the inside; the furniture's
  placements (static props) told the rooms apart for hand-placed tour cameras.
- In-game `util.TraceLine(...).HitTexture` names a surface's material at a spot when `where.py`'s clusters are too
  coarse (the roof deck).

**Cameras on a map of rooms in a void** (FX, 2026-12-08)
- `survey.py` put most of its spots outside the rooms (on their roofs, looking into the void). `anchor_cams.py --pick 1
  700` from the map's soundscapes and teleport destinations gave one camera in each of 47 rooms.
- Find what a surface is before theorising: an in-game `util.TraceLine` from the camera gives `HitTexture` for brushes
  (`**studio**` for a static prop: then the nearest static props' models and `mdl.materials`); a trace that passes
  through a drawn quad points at the add-on's own meshes (the restored mirrors).

**Other remasters' development mods in the PoC** (FX)
- The PoC held six junctions to other remasters' development mods (`rtx-remix/mods`), which replace the shared Valve
  textures on any map. Take them out for a map's sessions (record each target), and put them back after.

**Cameras from the lights' names** (GA, 2026-12-08)
- The mapper named each room's lights (`light_kitchen`, `light_bedroom`, ...). A camera at the room's AI node farthest
  from its lights' centre, on the floor right under them (nodes below the lights' median height), looking at the
  centre and turned to the longest sightline within 35 degrees (props count: `MASK_SOLID`), gave half the tour at
  once; one round of hand placements did the rest (`helpers/pick_cams.py`).
- A noclip player touches no trigger: the original's frames missed the bathroom mirrors, which a trigger enables
  while the player is in the bathroom. Read a map's triggers before matching what a room shows.
- The physics gun's glow sprite showed in the original's frames (the player stands at the camera): strip the weapons.

**Empty rooms under stock RTX** (GA, 2026-12-08)
- In a fresh RTX start the engine's `r_drawstaticprops` was 0 with the package's own static prop renderer off
  (`rtx_spr_enable 0`): stock RTX showed empty apartments (they are 529 static props). It did not happen again in later
  fresh starts and its cause was not found; the remaster keeps it at 1 while the map runs.

**A helper that sets the sky clock gives a map's own sky up** (OD, 2026-12-16)
- With a sky file making the map's own sky the default, any change of a `nativeloader_sky_*` setting counts as the
  player taking the sky over: a test helper's `nativeloader_sky_hour 14` (in `ready.py`, `settle.py` and at the end of
  every `session.py` run) put the RTX sky's clouds in the bridge's window for the rest of the session. Leave the clock
  alone on such a map (`--keep-sky`), and check `NATIVELOADER_SKY.mapSky().shown` when the sky looks wrong.

**Another session holds the PoC: a game copy of your own** (OD)
- A copy of the vanilla install (`robocopy /E`, the loader's `winmm.dll` and `wsock32.dll`, `poc_session.py --root
  <copy>`) with its own lock and hidden desktop keeps two remasters apart. `robocopy` follows junctions: it copied 31 GB
  of another remaster's linked content until those folders were left out. A second launch while the copy's game runs
  fails in the runner's log ("a game from this install is already running") while the launch script still prints a
  runner pid.
- Several sessions share one GPU: a local AI pass pauses while any game runs. Agree on windows by message, and encode
  textures on the CPU meanwhile (NVTT's `--no-cuda`).

## Matching the original's look

Flux 2 RTX's first build failed the user's inspection: "a style change is required. Your work should match the
original style of the map as good as possible." What it took, in the order that paid most (FX, 2026-12-08, RTX 5090,
4K; measured over 43 tour cameras against the original's frames).

**Shoot the original first** (FX)
- Every tour camera and Workshop view in the PoC without RTX (the loader's `remix off`, the player placed at the
  camera, a `CalcView` hook of the script's own, the engine's `jpeg` command: a window capture of plain D3D9 on the
  hidden desktop is black). Measure every change against those frames per camera; without them "looks better"
  drifted away from the map.

**A flashlight that lights nothing in a black place** (BM, 2026-12-23)
- Places the original leaves black came to -5 to -8 EV on the auto-exposure, in which a flashlight drowns too. While it is on
  the add-on stops at -1.5 EV: `Player:FlashlightIsOn()`, or the RTX package's flashlight, whose client asks the hook
  `RTXFlashlightHidden` for each lit player every frame. Check a black room with the light on before shipping exposures.

**Fix the exposure, per room** (FX)
- Remix's auto-exposure takes every view towards middle grey: dark rooms came out grey, a white room grey, a bright
  one dim (a median error of 0.74 EV, 4 of 43 cameras within a quarter of a stop). With
  `rtx.autoExposure.enabled False` and `rtx.tonemap.exposureBias 0` half the cameras were within 0.5 EV already.
- The rest is a room table: each BSP visibility cluster goes to the nearest tour camera whose PVS holds it, each
  camera's room gets the EV at which the frame's mean displayed brightness (sRGB, clipped) matches the original's (a
  bisection on the EV), and the add-on sets `rtx.tonemap.exposureBias` from the camera's cluster, eased. Measure at
  EV 0, then once more with the table in force: 0.01 EV median, 41 of 43 within a quarter.

**The RTX package's tone curve bleaches** (FX)
- Psycho17, the default operator, has Hunt-effect bleaching: neon grids and magenta checkers came out pastel. A
  stylised map wants `rtx.tonemap.tonemapOperator 0` (scale and clip, as Source) while it runs.
  `rtx.tonemap.psycho17.bleachingIntensity 0` turns the whole image black.
- Superseded for the user's maps on 2026-12-10 (GA): "don't use \"None\" tone mapper", and adjust the post-process.
  Measure the curves instead (below).

**A real tone mapper, measured against the original** (GA, 2026-12-10, RTX 5090, 4K)
- None left GTA V Apartment's frames flat: against the original at the same brightness, 0.81 of its saturation and
  0.84 of its contrast. All nine operators (0 None, 1 ACES Hill, 2 ACES Narkowicz, 3 Hable, 4 AgX, 5 Lottes, 6 Psycho17,
  7 GT7, 8 Neutwo) were shot on 14 views, each set live through the add-on (`helpers/tm_ab.py`), and compared after
  scaling each frame to the original's mean luminance (`helpers/tmcmp.py`: CIELAB dE, chroma ratio, hue shift,
  contrast). GT7 was closest (dE 7.72, contrast 0.95); Hable kept the hues best; ACES turned reds orange (7 degrees),
  AgX washed them out (0.55), Neutwo drew exactly as None, and Psycho17's bleaching setting changed nothing.
- Every curve left the colour less saturated than Source's. The runtime's grading (`rtx.tonemap.colorGradingEnabled`,
  `saturation`, `contrast`) closes it, but its contrast is steep: 1.02 already pushed the colour 21 % past the
  original's and 1.05 by 32 % with a 12 degree hue shift, while saturation is near linear (1.04, 1.08, 1.12 gave 0.90,
  0.94, 0.98). GT7 with saturation 1.10 and contrast 1: saturation 1.00 and contrast 0.99 over 29 cameras.
- Post-process from Lua (`rtx.bloom.*`, `rtx.postfx.*`): a soft bloom (`burnIntensity` 0.6; the runtime's 1.0 is
  strong) and a light vignette (0.25 from 0.8, softness 0.4); motion blur and chromatic aberration off. Neither
  showed in frame time. The exposure table moves with the curve (GT7 needed +0.72 EV): calibrate after choosing.

**UnlitGeneric is not lit** (FX)
- Remix lights every surface: unlit walls came out shaded, shiny and with corners, unlit pictures dark. Give each an
  unlit replacement: its colour emits at 1 / the fixed exposure, its albedo a tenth of the colour (light barely moves
  it). WorldUI is no substitute (it emits twice the albedo and stays lit).
- A texture that scrolls (`texturescroll` proxies: neon grids, pulse lines, screens) keeps its whole colour as the
  albedo, or DLSS ray reconstruction smears it.
- An animated unlit texture needs a material per frame hash (and preloaded textures: a streamed frame was a blurred
  low mip while it showed); drop the whole texture's composite, which claims every frame's hash first.
- Black void walls: a dielectric's 4 % reflection at roughness 1 spread nearby lamps into grey glows and mirrored the
  scrolling grids into smears. Smooth and a black metal (`metallic_constant 1`: a metal's reflectance is its colour)
  they are black.

**Look behind the sky faces** (FX)
- A room of `toolsskybox` walls can hold a `func_brush` box of an unlit texture just inside them (Flux 2's sea room:
  the white void is `flux/sky` on a func_brush at the room's own extents). Brush entities' faces are stored relative
  to the entity's `origin`: add it before comparing positions.

**Every flat colour moves** (FX)
- The RTX fixes' solid-colour fixer (`rtx_solidcolor_<material>_rt`) gave all sixteen of Flux 2's flat-colour
  materials other hashes in a later session. Scan the live game for materials whose `$basetexture` starts with
  `rtx_solidcolor_` and keep their own textures (the add-on's `mapTextures`).

**Detail textures can hand Remix the lightmap** (FX)
- The realworldtextures2 pack's detail textures (DXT5, no mipmaps) made Remix draw the lightmap as the material's
  colour: a parquet floor came out black with orange luxel blocks, and the albedo debug view showed them. Leaving
  `$detail` out at run time (`SetUndefined`, `Recompute`, put back on leaving) fixed it; the replacement has the
  detail baked in.

**VRAD's attenuation is not inverse-square** (FX)
- A light entity's brightness is the light at 100 units (VRAD scales by `c + 100 l + 10^4 q`), so a
  `_linear_attn 1` light lights a room's far end ten times brighter at 1000 units than a quadratic one of the same
  brightness. Match each to its own falloff at a room-scale distance (384 units on Flux 2: the bowling alley went from
  2.6 EV too dark to 0.7). A bigger sphere radius does not soften a hot spot: a sphere lights what is outside it like
  a point.

**A tour camera can miss brush entities** (FX)
- A `func_door` was dormant at capture time in several tours and the garage looked open; it drew once the player
  stood at the camera with the server's visibility updated. Check a room that differs from the original by its
  entities before changing materials.

**Calibrating split rooms** (GA)
- `calib.py` takes a room's previous EV from its region in the base `exposure.json`; a region newly split off another
  (the garage's hall from its bays) is not there and got the default, off by more than a stop. Give a new region its
  parent's EV first.

**When the AI runs** (GA, 2026-12-08)
- OpenAI's key can expire before the user's stated date: it answered HTTP 401 `expired_secret_key` on every request
  (nothing charged). Check it with a free `GET /v1/models` before planning; the plan stays for a new key.
- The AI guard looked for `gmod.exe`; the main branches' game is `gmod_win64.exe` (the user's field game was one).
  Watch both.
- The second GPU machine (a laptop RTX 4090) did about 1.5 jobs a minute; this PC's RTX 5090 did 442 small jobs in
  11 minutes. Splitting the list (the remote from the front, here from the back) only pays for the large textures.

**Matching a game you cannot capture from the same cameras** (OD, 2026-12-16)
- The user's screenshots of the original game were other views than the map's cameras. Compare statistics of the same
  kind of place instead (`refcmp.py`, `refrank.py`: luminance percentiles, near-white share, saturation, colour cast of
  the bright and middle tones). Stock RTX scored 0.58, the game's materials 0.46, the rig's own colours 0.25, GT7 at
  -0.5 EV 0.19; contrast through the grade made it worse. The game's interiors keep deep darks (median 0.27 against
  0.45) with the panels blown white.

**A 40-second freeze after the spawn: Source rebuilt the AI node graph** (FA, 2026-12-19)
- Symptom: a rebuilt map mounted as a folder add-on froze once for 40 s about a second after the spawn (a bench's 12 s
  start timer took 53 s); the author's copy of the same map peaked at 0.15 s. Its brush-only and models-only variants
  froze too.
- Cause: Source rebuilds the node graph when the BSP is newer than `maps/graphs/<map>.ain` (file times). Inside a .gma
  every file has the archive's time, so players never see it.
- Fix: give the .ain (and the .nav) the BSP's time in a folder add-on. Time the start with a frame log before blaming
  the content.

**The PoC is the public build: `gmod_win64.exe`** (FA, 2026-12-19)
- A window lookup by the game's file name (`game.py`, `gmod.exe` only) found nothing since the PoC became the public
  build on 2026-12-17 (`gmod_win64.exe` at its root): the session's drivers waited for their deadlines. Match both.

## Packaging and licensing

**A package twice its budget: another packer's folder inside** (BM, 2026-12-23)
- The plan said 3.91 GB, the `.gma` was 7.83: the work folder, copied from November's, still held that packer's `textures/`
  beside the new `t/`, and the standalone check read `t/` only. `pack_mod.py` now clears everything else from the packed
  folder, checks every file in it, and stops over the budget. Read the archive's size before the test, not after the upload.

**`gmpublish update` applies the archive's type and tags** (FA, 2026-12-19)
- An update replaced the item's tag "movie" (the author's own, set on the page) with the addon.json's "build". Put the
  item's type and tags (`ISteamRemoteStorage/GetPublishedFileDetails`) in the addon.json before an update; its title,
  description and preview stay.

**Every replacement in 4 GB** (GM, 2026-12-02)
- The build was 14.4 GB, and `pack_mod.py`'s rules from gm_boreas (every world texture above 0.01 % at 2048, never
  below the game's own size) left 9.4 GB at the lowest prop density. What fit, every replacement and its maps kept:
  4096 for the 22 surfaces above 0.2 % of the map's faces, 2048 above 0.1 %, 1024 above 0.01 %, 512 below; props by
  density down to 2 texels a unit; the game's own size kept only for the fifth of textures seen most (faces on the map,
  or prop instances times surface), half of it elsewhere, where they are drawn small or far anyway; normal maps one
  size below their colour except on the largest surfaces (3.86 GB). Dropping the least seen replacements instead
  would have dropped 1,223 of 1,712 textures for the same bytes. Unlit pictures on brushes count as world surfaces
  (their share), not as props of unknown size.

**A package manifest over the loader's 1 MiB** (GM)
- `nlctl` refused the package: `native/manifest.json` lists every file with its size and SHA-256, indented, and 5,689
  textures under the build's names (`<texture>_<kind>_<digest>.<k>.rtex.dds`) made 1.4 MB against the loader's
  1,048,576-byte limit. The packed copy now names each file `t/<10 hex>.<k>.dds` (SHA-1 over the composed source's
  digest, the kind and the size kept) in a short folder (`gmall2_rtx`): 976 KB, and 265 maps that several textures share
  became one file each. Size the manifest before packing a map of thousands of textures: loader 1.1.0 reads 4 MiB (ADR
  0339), but one a player has not updated skips the package. Beyond that, `.usdz` archives (ADR 0340).

**A mod that fits ships whole** (AG, 2026-11-19)
- `pack_mod.py` applied its size caps (1024 for the long tail of world surfaces, props by density) even when
  the whole mod fit. It now keeps every texture whole when the full mod is under the budget (gm_csgoagency:
  about 2.1 GB of 3.96).

**`nlctl` refuses a hard-linked package folder** (MH package, 2026-10-29)
- `package_content.py --link` stages hard links to avoid copying 3.3 GB; the linked build is checked as the
  packed archive instead. The build took 9 s: 500 files, 3,322,961,921 bytes; `gmpublish create` uploaded it
  in 50 s as a hidden item; Steam installed it byte-identical.

**Derived textures and where they went** (2026-10-29)
- Modern House's textures derive from another author's map: its branch stays local and its item hidden (the
  user chose "Keep it local"). Check the same before shipping any remaster; poolrooms' upscaled plaster and
  ladder textures are committed on the pushed fork branch and in the RTX package, which this rule would
  question (ask the user).

**A remaster leaks into other maps** (MH, BR, 2026-10-27)
- Hash replacements are global. Backrooms replaced 209 base-game textures, so they look Backrooms-tuned on
  every map; on modern_house five textures kept other mods' versions because those folders sort first.
  Decide per texture (tag, leave to Remix, or accept) and tell the user.

**Pack at the size rules' highest density even when the build fits** (AM, AA, 2026-12-06)
- A budget that holds the whole build keeps every file as built (the mall 1.45 GB, the apartment 715 MB). A budget just
  under it makes `pack_mod.py` choose by its rules, at their highest density (16 texels a unit): the mall 773 MB, the
  apartment 427 MB, gm_construct_renovation 2.4 GB to 1.13. Do it when the user asks for a size-optimized package. The
  packages' tours matched the development builds' (mean pixel difference 0.5-3.9 of 255).
