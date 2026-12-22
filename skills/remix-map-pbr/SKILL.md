---
name: remix-map-pbr
description: Remaster a Garry's Mod map for RTX Remix (GMod RTX). Extract the Workshop map, classify its materials from their VMTs, make PBR maps (PBRify upscale, normal, roughness, height; albedos optionally re-rendered by OpenAI's image model and scored), build a Remix mod keyed by live-checked texture hashes and a map-only Lua add-on (Remix API lights, sky, exposure, mirrors, glass, water, visibility), then tour, compare with the original and stock RTX, measure and package. Use it when a map should look PBR or RTX-remastered, map textures need PBR maps or upscaling, the game's own weapons and spawnable items need PBR (Half-Life 2 PBR RTX), or the task is a map's Remix mod, lights, sky, plants, mirrors, water, caustics, artifacts, slow loading, culling or low frame rates under GMod RTX, or a map before/after. Not for characters (mmd-remix-pbr); a remaster's Workshop upload, and a map whose Remix mod is already finished (ported, not remade), follow workshop-content-pack.
---

# Map remaster for RTX Remix (Garry's Mod RTX)

A remaster never touches the map file. It layers two halves on it at run time:

| Half | Folder in the game | What it holds |
| --- | --- | --- |
| Remix mod | `rtx-remix/mods/<map>_rtx/` | `mod.usda` (root layer, sublayers), `materials.usda` (one `over "mat_<HASH>"` replacement per texture hash), `textures/*.rtex.dds` |
| Lua add-on | `garrysmod/addons/<map>_rtx/` | starts on its map only: Remix API lights on the map's own fixtures, the exposure of each place, scoped Remix options and engine settings, map fixes (mirrors, water, sprites, solid colours), visibility |

Both halves are needed. Without the add-on the materials still load, but the RTX package's own map lights run: a Remix
API light for every light entity of the map or, with the player's `rtx_lightupdater 1`, a helper model drawn at each
light every frame (1,069 of them held modern_house at 22 fps).

## Where the pipelines are

The pipelines are Python scripts on branches of the user's fork of the RTX fixes (gmRTX; `<fork>` here, GPL-2.0), in
`source/<map>_rtx/tools`, each copied from an earlier map's. This skill describes them and holds none of their code.
[README.md](README.md) lists every map with its branch and what it added, and says where `<fork>` and `<map work>` are.
`git -C <fork> worktree list` shows where each is checked out: since Vacation Pool in `<map work>/<name>/rtx`, beside
its session scripts in `<map work>/<name>/helpers`.

**Start a new map from gm_frutiger_aero's** (branch `claude/frutiger-aero-rtx`), the newest with every stage. Put into
the copy what no pipeline, or only another one, has:

- the gate that keeps the add-on out of a start without RTX (`references/pipeline.md`, "Nothing without RTX");
- a menu entry instead of the `<prefix>_reload` command, which server anti-cheats take for a cheat (there too, "Reloading
  from the menu bar");
- `TEXTUREFLAGS_NOLOD` on every tag texture: `write_vtf(path, pixels, flags=FLAG_EIGHTBITALPHA | FLAG_NOLOD)`, since
  `vtfwrite.py`'s default leaves it out (ADR 0426);
- the camera's visibility cluster without NikNaks: `VisibleSet` and `CameraCluster` in OMV Dijiang's `cl_main.lua` ask
  the RTX fixes' own map interface, `RTXMap` (ADR 0390). The RTX package carries no NikNaks since 2026-12-11 (ADR 0389),
  and without a cluster every light stays on and every place takes the default exposure.

For a map built from a game's own exports take OMV Dijiang's (`claude/omv-dijiang-rtx`): the game's maps instead of AI
(`game_pbr.py`; lessons, OD).

A map that already has a finished Remix mod is not remastered again. Port it with the workshop-content-pack skill:
`port_classic_mods.py` keeps what each hash showed when several mod folders become one. Another author's map mod needs
the author's permission; check first which texture hash it was made with, since a mod keyed by Remix's default XXH3
applies to nothing under the RTX package until `rekey_mod_hashes.py` re-keys it.

Read the references when you reach their stage:

- `references/pipeline.md`: setting a new map up, the folders, every stage and script, recipe and light keys, the
  add-on.
- `references/remix-hashes-and-layers.md`: texture hashes (predicted, live, drift), the mod's USD, what the runtime
  accepts, mod priority, reloads, tag textures, how a mod reaches players.
- `references/testing.md`: a session on the test copy, cameras, tours, comparisons with noise floors, frame times,
  visibility checks, a package alone, the Workshop screenshots.
- `references/lessons.md`: what went wrong on each map, by symptom, cause and fix. Search it for the symptom first; this
  file cites its entries by the map's letters (AH, FX, ...), which its first paragraph explains.
- `references/game-assets.md`: the game's own weapons and spawnable items, without a map.

## Ground rules from this user

- **Measure; don't eyeball.** Frame times per camera with the run-to-run noise next to them, pairs with a noise floor,
  how many predicted hashes matched the live game. Say "within the noise" when it is.
- **Match the original's look.** The user failed a build whose style had drifted: "Your work should match the original
  style of the map as good as possible" (gm_flux2, 2026-12-08). Shoot the map without RTX at every camera first and
  measure against those frames. Never the "None" tone curve (2026-12-10).
- **Ask which permissions this task has, before you start:** ending or restarting game sessions, committing, the
  network, OpenAI usage. A grant holds for its task. Without one: never restart, quit or kill the user's game; start
  your own sessions with `-multirun` and end only those; never stop a game process you did not start; commit only when
  asked. The fork's map branches are never pushed (Modern House's by the user's explicit choice).
- **Config files.** Never edit Remix `user.conf`. Ask before editing `rtx.conf`, `dxvk.conf` or the game's `cfg` files.
  A remaster sets its Remix options live from Lua while its map is loaded and puts them back when it unloads; it writes
  no config file and leaves the player's archived choices alone.
- **Ask before downloads or the network:** subscribing to the map, rpai's `setup.ps1` (model weights), the Remix
  Toolkit, Workshop pages. When free resources are allowed take CC0 ones (Poly Haven, ambientCG), keep them under this
  repository's `out\` and credit them in the doc page.
- **OpenAI.** "Avoid wasting usage" (2026-11-20): plan per texture, reuse earlier answers, pilot the heroes, then send
  the rest in realtime, not as a batch (their choice of 2026-11-21). The key comes from the environment variable
  `OPENAI_API_KEY` only: never print it or write it to a file, a log or a commit.
- **Installs.** Develop and test on the PoC, `<PoC install>` (a copy of the public build refreshed every morning, so the
  game is `gmod_win64.exe` at its root; ADR 0422). Touch the field install only when the user asks, after backing up
  what you will change. Never write into `GarrysMod_RTX_c` or its backups.
- **The map stays untouched.** Steam's files and the map author's files are never modified, unless the map is the user's
  own and they ask for a change in it.
- **Derived assets.** Textures upscaled or derived from another author's map are still that author's work: keep them
  local or in a hidden Workshop item unless the author's terms allow more; anything public is the user's decision. Never
  commit extracted map files or generated textures (`map_extract/`, `work/` and the mod's `textures/` are git-ignored).
- **Licence of the tools.** A new pipeline is a copy on a branch of the GPL-2.0 fork; never copy its code into this MIT
  repository.
- **Names.** A remaster, its folders (`<map>_rtx`), package id (`<map>-rtx`) and titles carry the map's own name only:
  no author, version or uploader tag (`check_pack.py` refuses them). The add-on's files must be
  `lua/autorun/<name>_rtx.lua` and `lua/<name>_rtx/`: the RTX package's render guard lets only such files set `r_novis`.
- **Never force `r_forcehwlight 1` or `r_forcehwskin 1`.** The first puts skinned models in bind pose (R3-016; the guard
  refuses it from Lua now), the second draws player and NPC models as faces without bodies.
- **Privacy.** Never search the user's `console.log`; read only what your own session wrote.
- **Shared game and GPU.** Other sessions use the same test copy and GPU: take the lock, tell them before a capture, and
  put back every option, link and entity you changed.
- **Ten Workshop screenshots with every map** (2026-11-21, "this apply to all future ports"): step 17.
- **Don't get stuck on side issues.** Note them, keep the evidence, move on. Report plainly what changed and how it
  looks, with the numbers and what was not checked.

## Prerequisites and setup check

| Need | Where | Check |
| --- | --- | --- |
| Python 3.12 with numpy, scipy, Pillow, xxhash | system Python, for every script except the AI stage | `python -c "import numpy, scipy, PIL, xxhash"` |
| rpai's venv (torch with CUDA) | `%USERPROFILE%\.rpai\venv` | this repository's `skills\mmd-remix-pbr\tool\rpai.cmd doctor` |
| PBRify_Remix weights (CC0) | `%USERPROFILE%\.rpai\models\pbrify`: `4x-PBRify-UpscalerV4.safetensors` (DAT), `4x-PBRify_UpscalerSPANV4.pth`, `1x-PBRify_NormalV3.pth`, `1x-PBRify_RoughnessV2.pth`, `1x-PBRify_Height.pth` | the five files exist |
| rpai's `ModelRunner` | this repository's `skills\mmd-remix-pbr\tool`, the newest `ai_tex.py`'s default | `<PREFIX>_RPAI` names another copy |
| NVTT exporter | `C:\Program Files\NVIDIA Corporation\RTX Remix\exts\lightspeed.trex.app.resources\deps\tools\nvtt\nvtt_export.exe`, hard-coded in `texlib.py` | the file exists |
| An RTX session | the PoC with the loader and the RTX package (Workshop 3829070317), put there per session by `poc_session.py install` (`references/testing.md`) | in game: `RemixLight`, `RemixConfig`, `RemixMaterial`, `RTXAgent` and `RTXMap` exist |
| The map | subscribed (ask first), or the user's own `.gma` | `<SteamLibrary>\steamapps\workshop\content\4000\<id>\*.gma` |

The offline hash prediction assumes `rtx.useObsoleteHashOnTextureUpload = True`, which the RTX package's
`classic_remix_defaults.conf` layer sets. Keep your own test game closed while the local AI stage or the DDS encoder
runs: a batch beside a game ended in `VK_ERROR_DEVICE_LOST` (BR, BM). `helpers/ai_guarded.py` pauses the AI while a game
runs. The user's game stays open, and the AI's speed uncapped (their word of 2026-12-07 on a character's maps).

## Workflow

Run the scripts from `source/<map>_rtx/tools` of your branch. `python` is the system one, `<rpai python>`
`%USERPROFILE%\.rpai\venv\Scripts\python.exe`. `<PREFIX>` is the map's environment prefix (`FRARTX`), `<prefix>` its
console and data-folder prefix (`frartx`). Whatever drives the game runs on the session's hidden desktop
(`references/testing.md`, "A session on the PoC").

1. **Scope with the user.** Map id and internal map names; the look (the original's style unless they say otherwise);
   the test install; the permissions above; where the result goes (local, hidden item, public) given the author's terms;
   the size allowed; the performance target (the user plays at 4K with DLSS and 4x frame generation on an RTX 5090).
2. **Set the pipeline up**: a worktree of the fork on a new local branch, the newest pipeline and add-on copied under
   this map's names, the old map's data cleared (`references/pipeline.md`, "Starting a new map").
3. **Extract.** `python extract_map.py [path to .gma] [--skip-gma]` unpacks the item to `map_extract/gma`, each BSP's
   pakfile, entities and static props to `map_extract/<map>`, and the faces to `work/<map>/faces.pkl`. An item uploaded
   years ago is a legacy LZMA `.bin`, which needs decoding first (lessons, AG). Look for console commands (`r_3dsky`,
   `mat_`, `r_`) in `lua_run`, `point_clientcommand` and `point_servercommand` entities and for the map's own Lua in its
   `.gma`, and count its static props (step 14).
4. **Cameras, then the original's frames.** One camera per place in `tools/cameras_<map>.json`, each with a `region` of
   its own: `anchor_cams.py --pick N GAP` (soundscapes and teleports), `survey.py <label> [count] [--box ...]` (floor
   faces), `place_cams.py --pick N GAP K OGAP` (large outdoor maps). Shoot them without RTX (`helpers/orig_tour.py`):
   the look is measured against those frames. Then tour stock RTX and look at every region for artifacts: black water,
   giant tiles, glow sprites, fake light cones, blue sheets for glass, missing textures and mirrors.
5. **Inventory and classify.** `python inventory.py [--top N]` lists every material by world area and prop instances
   with its shader, textures and VTF formats; `classify.py` maps each to a class by regexes on the names (VBSP's cubemap
   copies stripped first), then `$surfaceprop`, then the shader. Read the class report before the AI stage: names lie
   ("tree" in "street", CS:GO's `railingglass` an opaque metal frame), and the VMT decides. `python contact_sheet.py`
   shows the base textures; pin mistakes in `tools/overrides.json`. Where the author tuned every VMT, take the recipes
   from those settings (`gen_classes.py`; lessons, FA).
6. **Hashes, predicted and live.** `python tex_jobs.py` writes `work/textures.json` (per texture: its predicted Remix
   hash per frame, format, materials, class, share, tint), decodes the sources to `work/src/` and writes the AI job
   list. Then load the map, move the player (not only the camera) through every region so its textures are drawn, and
   run `python live_hashes.py`. Take the RTX fixes' solid-colour render targets and the package's placeholder out of
   `work/live_hashes.json`, and run `tex_jobs.py` again to merge the rest. `python gen_maptex.py` lists the solid-colour
   materials that the add-on gives their own textures back (`mapTextures`): the hash of the render target the fixes put
   there changes with the game's build and the package, so never key a replacement to it. Report the match count, and
   list the replaced textures that no live hash confirmed: each is a guess until drawn. Check the map's hashes against
   `packages/runtime/layers/classic_remix_defaults.conf`: a texture listed there as a particle, world-space UI or
   ignored needs a tag (step 8). Details: `references/remix-hashes-and-layers.md`.
7. **AI maps.** `<rpai python> ai_tex.py ..\work\jobs_ai.json [--only name,...]` writes `work/ai/<name>/`: the upscaled
   `albedo.png`, `normal_raw.npy`, `rough.png`, `height.png`; a finished job is skipped on the next run. On a map of
   thousands of textures `tex_jobs.py`'s visibility limits choose the jobs (GM). Crop one spot from source, input,
   output and final to check. **With OpenAI's colours** (`references/pipeline.md`, "OpenAI colour") keep this order, or
   tiling textures lose their bands:
   1. `oai_tex.py --plan [--reuse <another remaster's work> ...]`, `--estimate`, a pilot of the heroes, then `oai_tex.py
      <names> --gen full|half`; meanwhile this first local pass for every tiling job at least;
   2. `python keep_dat.py`: that pass's colour kept in `work/ai_dat`;
   3. `python oai_tex.py --prepare`: its last line must count every kept tiling layout as `band`; an `offset` for a kept
      layout means its first pass is missing from `work/ai_dat`;
   4. `<rpai python> ai_tex.py ..\work\jobs_oai.json`, the second pass; after a re-prepare delete the `done.json` of the
      finals that changed first, or their jobs are skipped;
   5. after composing, `python band_audit.py ..\work`: what it lists must be a tone change or a near-flat panel, each
      looked at against its source on a 2x2 sheet.
8. **Hand-made materials, stand-ins and tags.** Generators write them into `tools/overrides.json`, beside entries
   written by hand: `gen_glass.py` (see-through panes from how Source blended them), `gen_unlit.py` (UnlitGeneric
   surfaces emit their own colour), `gen_selfillum.py` (`$selfillum` at its tint), `gen_handmade.py`, `gen_tags.py`;
   `gen_flat.py` makes stand-ins for the flat colours the AI skips, `gen_mirrors.py` the mirrors' quads and tag. A
   texture is glass when its VMT says so (`$translucent`, `$alphatest`, an alpha that varies), not its name. Where a
   replacement must apply only on this map, or to one of several materials that share a texture, or to a texture the
   classic defaults list, the add-on binds a small tag VTF of its own and the mod targets the tag's hash
   (`gen_tags.py`).
9. **Compose.** `python compose.py [--only ...] [--force]` turns the AI outputs and the originals into
   `work/tex/<name>/*.png` and `work/composed.json`, from the class recipe (`RECIPES`) and the per-texture changes in
   `overrides.json` "textures". Look at the maps before building. Don't bake a world or prop material's tint: Remix
   applies it live (L3). Where the source has no detail to upscale, use CC0 photoscans (`micro`, `scan`,
   `plant_atlas.py`).
10. **Build the mod.** `python build_mod.py [--no-prune]` encodes the DDS with NVTT, writes `materials.usda` and
    `mod.usda` and prunes unused files. `<PREFIX>_PRELOAD=1` preloads the textures: do it for a mod up to about 1.4 GB,
    since streamed floors stay soft at grazing angles; a larger one streams, with its most-seen floors preloaded one by
    one (`"inputs": {"preload_textures": true}` in `overrides.json`). Keep DDS names to `A-Z a-z 0-9 _ . -`: an `@`
    drops the whole layer without a message. Leave the DDS quality at `normal` (production BC7 runs for hours on the CPU
    for no visible gain). Restart the game to judge a rebuilt mod; a brand-new mod folder is found only at a start or
    with Alt+X, Enhancements, Loaded USD Files, "Rescan Mods & Reload USD Stage".
11. **Lights.** Edit `tools/lights_style.json` and `FIXTURES`, run `python gen_lights.py [--report]`; it writes the
    add-on's `lights.lua`. Sources come from what the map really has: lit fixture models (lens size from the model
    geometry), by the skin they are placed with, emissive brush faces, and the light entities no fixture accounts for,
    at the mapper's colours and falloff; not Source's faint fills or fake-glow lights. Each light records its visibility
    cluster and, when its entity is named, a switch group the add-on's server follows. The add-on hides the game's own
    lights from Remix only once its own exist, suspends the RTX fixes' light-updater hooks for the map and turns
    Light2RTX's autospawn off.
12. **Sky, exposure and tone.** Decide whose sky the map shows:
    - the RTX package's (`sky = nil` in `sh_config.lua`), the default and the user's preference: the player's time and
      weather on the Enhanced sky, starting at the map's own sun. Follow its sun for night lights. A map may bring a
      weather of its own, set through the player's settings and put back (`cl_weather.lua`; TH);
    - the map's own skybox as a picture: a sky file, no Lua (`data_static/nativeloader/sky/<map>/<id>.json`,
      [docs/MAP_SKY.md](../../docs/MAP_SKY.md)), its faces replaced in the mod;
    - a sky that belongs to the place and needs an API sun or a haze (space, a stormy dusk): `rtx.skyMode 0`, and answer
      `NativeLoaderSkyOwner` and `NativeLoaderSkyFixed` from the add-on's load, setting it only while
      `NATIVELOADER_SKY.takenOver()` is false (ADR 0248).

    A 3D skybox is drawn at its true scale by the add-on (`gen_skybox.py`); the package shows one itself only at scale
    16 under the map's own sky. Then match the exposure of each place to the original's frames (`helpers/evcmp.py`,
    `helpers/calib.py`, `gen_zones.py`; a bias on Remix's auto-exposure under the player's sky, fixed only where the
    add-on owns the sky), choose the tone curve by measuring all nine (`helpers/tm_ab.py`, `helpers/tmcmp.py`), set a
    soft bloom and a light vignette, no motion blur or chromatic aberration, and calibrate the exposures again.
13. **Mirrors, water and clean-up.** gmRTX deletes `func_reflective_glass`: `gen_mirrors.py` writes the quads and a tag
    texture, and the add-on draws them in `PreDrawTranslucentRenderables`. Water belongs to RTX Water: answer its
    `RTXWater_MapProfile` hook from the autorun file with a type (`clear`, `pool`, `lake`, ...) and add no caustics or
    layers of your own (TH). Hide glow sprites, fake beam cones and particle rain on the server at `InitPostEntity` and
    `PostCleanupMap`. Fix a texture's category from the add-on: IGNORE hides fake shafts and solid-colour shine
    overlays, removing DECAL_STATIC stops an overflowing tint and lets a floating hologram draw.
14. **Visibility.** The RTX package draws the whole map and every prop each frame, behind the camera too. Keep that
    where it is affordable: culling gained nothing on small maps, and what is culled is missing from reflections,
    shadows and bounce light. The server still sends only the entities of the player's area; Modern House's `gen_vis.py`
    and its server hook add cover points for the rest. Where the frame is the CPU's (thousands of static props, the GPU
    a quarter busy), cull props to the view (`<prefix>_cull 1`), then try `<prefix>_vis pvs`. `<prefix>_vis pas` widens
    the PVS to the rooms next door on the x86-64 branch's engine; on the public and dev branches' engine the add-ons
    draw the whole map for it, because the user saw too much missing there (CC). `references/pipeline.md`, "Visibility".
15. **Tour, compare, decide.** With the build linked into the PoC (`helpers/links.py setup`), `python tour.py <map>
    <label> [camera ...]` shoots every camera with a contact sheet. Fix what looks wrong, rebuild, restart, shoot again.
    `python times_tour.py` shoots outdoor maps at each time of day. `python compare.py <after> [before]` builds the
    gallery and the before/after pairs from `gallery.json`. A change to a standard needs an A/B with a noise floor and
    the user's decision (`references/testing.md`).
16. **Performance and loading.** `python perf.py <map> <label>` prints median and 99th-percentile frame times per
    camera; measure stock RTX in the same session (`stock.py on`), frame generation off, on a quiet machine, and say
    whether the session was a console or a menu start. `python abtest.py [camera ...] [--variants ...] [--reps 2]`
    switches one cost off at a time. Take the load time from the `map` command to the add-on's `created` line.
17. **Docs and package.** Write `docs/<MAP>_RTX.md` in the fork (what changes, measurements, install, console commands,
    rebuild table, what was not checked) with `docs/<map>_rtx/{gallery,compare,workshop}`. When the user asked for a
    package, `python pack_mod.py [--budget BYTES] --gma <out>` copies the mod under short file names, checks that it
    stands alone and builds the content package with this repository's `tools/package_content.py` (give it this map's
    title and description, and for an update the item's own type and tags: the archive's replace them). It keeps every
    texture whole while the mod fits the budget; a budget just under the build applies its size rules, which at their
    highest density cost nothing visible (AM, AA). Keep the default package layout: the switch to the other one is the
    user's (ADR 0391). Check the archive with `nlctl manifest` and workshop-content-pack's `check_pack.py`, then run the
    map on the PoC with nothing but the package's files (`references/testing.md`, "A package alone"). The ten
    screenshots, package or not: `python workshop_shots.py shoot <map>` captures the views of
    `tools/workshop_<map>.json`; `python workshop_shots.py export <map> <view> ... --out <package
    folder>\workshop_screenshots [--no-overlay]` writes the chosen ones numbered, 1920x1080 and under 1 MB. Send them to
    the user. A Workshop item only on the user's request, by workshop-content-pack's procedure: a Windows Defender check
    of the `.gma` and its unpacked files (`tools/av_check.py`) and a start on the dev branch's copy come first (ADR
    0399). An upload changes the archive and the change note, never the item's page, which would go to Steam's review.

## Standards and decisions (with the numbers)

Decided or confirmed by the user:

- **Nothing the path tracer needs is culled** where the frame affords it (2026-10-27: "the culling is too aggressive and
  when entered a room, the room next to it are hidden"). Modern House draws all of it with all 341 lights on: 16.6 ms
  against 17.1 with the old culling, inside the ±2 ms noise. A map of thousands of props culls them by default (Garry's
  Mall 2, Frutiger Aero), with a switch to draw everything.
- **Water is calm and uniform** (2026-10-26) and RTX Water's alone: "let RTX water handle everything" (2026-12-13).
- **One package per map, and it stands alone** (ADR 0023; 2026-11-20: "keep them, the gma must be standalone"): every
  texture its map's materials name is inside, also those another remaster replaces. The folder that sorts first owns a
  shared hash on every map; that was accepted.
- **Nothing without RTX** (2026-12-13, ADR 0395): in a start without RTX the add-on does nothing at all.
- **A real tone curve, chosen by measurement** (2026-12-10), with a finished post-process. What won: GT7 (GTA V
  Apartment, with grading saturation 1.10; Dijiang), Psycho17 (Concrete City), Hable (Construct Renovation), Neutwo at
  saturation 1.25 (Thermae, which the user wanted "very white and bright", and Frutiger Aero).
- **Low-resolution textures may be replaced, not only upscaled** (2026-11-08), with free resources; the layout (joints,
  stains, tones) stays.
- **Size.** The user names the limit per map. Steam took a 5.7 GB `.gma` (3850506859); vanilla Garry's Mod refuses to
  mount one over 4 GiB, which the loader reads all the same. A remaster of several maps can be cut into one package per
  map (workshop-content-pack's `fit_map_mod.py`).
- **A map's own fixed sky stays** under the player's own time and weather until they change a sky setting on that map
  (ADR 0248, 2026-11-20).

Set by the sessions and not contested (re-measure before calling them standards for a new map):

- **Texture sizes** (`tex_jobs.py`): world textures 4x their source, at least 2048 and at most 4096; 4096 only when they
  cover 0.2 % of the map's faces, at most 1024 or twice the source below 0.01 %. Props 4x, 512 to 2048, and 1024 when
  seldom seen. DAT for world textures and props seen often or up close, SPAN (about 40x faster) for the rest.
- **Height maps** only on world textures of floor and masonry classes, never on model UV islands (parallax shows their
  seams), nor on plaster, wallpaper, ceiling tiles or glazed tiles; `displace_in` 0.0008-0.008 (the depth as a fraction
  of one texture repeat).
- **Roughness by finish:** matt plaster 0.80-0.95, concrete 0.66-0.93, polished concrete 0.20-0.46, marble 0.04-0.17,
  glazed tile 0.12-0.40, satin oak 0.28-0.58, gloss lacquer 0.05-0.22, chrome 0.035-0.14 metal with F0 lifted to 0.62,
  aluminium 0.28-0.52 metallic 0.85 without lift, painted steel 0.30-0.60 (a dielectric), fabric 0.85-1.0, lawns
  0.88-1.0. Nothing but a mirror under 0.035: below about 0.03 the runtime takes its perfect-mirror path.
- **Colour:** `style_lock` holds every albedo to its original's colour and tone at a scale of 1.5 % of the side; 0 for
  chrome.
- **Lights:** radiance in linear Remix units, capped at 2000 (a stronger source grows its radius instead), entity
  brightness compressed above 1000. Kelvins: offices 4000-4500, homes 3200-3500, sconces and lamps 2900-3000. Pale
  saturated entities (`max_saturation` 0.6). A distant light's radiance is what a white surface facing it shows: a sun
  is about 4-6, never 2200. By day, where the sun lights a room, make its lights night lights (VP, CA).
- **Glass:** thin-walled for brush panes (IOR 1.52, thickness 0.25), or an open volume turns emerald; mirrors metallic
  1, roughness 0, on a tag texture.
- **Emission:** an unlit picture at 1 (its colour as Source drew it), lamp lenses at 8, a `$selfillum` mask at its tint,
  at most 3; no fixed glow on distant views the sun lights, which would glow at night.
- **Lights cost by being there**, hardly by their number: 1-3 ms at 4K on most maps. Report it, and give the player the
  switches (`<prefix>_fast`, `_cull`, `_lights 0`, `_window_glass 0`).

## Other commands

| Command (from `source/<map>_rtx/tools`) | What it does |
| --- | --- |
| `python game.py con <text>`, `lua <code>`, `luafile <file>`, `shot <name>` | drive the running game: console, client Lua, a screenshot |
| `python where.py <regex> ...`, `plan_map.py [--zmin Z] [--zmax Z]` | where a material or model is; top-down plans with lights and named places |
| `python shoot_points.py <label> <points.json>`, `explore.py <label>` | named points, or every player start, as pictures |
| `python inspect_tex.py <out.jpg> <texture> ...` | crops of a texture's source and composed maps side by side |
| `python stock.py on\|off [--all-vis]` | the running map as stock RTX, and back |
| `python wallclock.py <label> [camera ...]` | frame times by wall clock: the engine's own never read over 100 ms |
| `python cullcheck.py <label> ...`, `vischeck.py <map> <label> [--shots] [--frames]` | what reaches the ray tracer per room |
| `python stackprof.py <seconds> <out.json> auto`, `--report <out.json> <tid>` | a CPU profile of the game's threads |
| `python addon_state.py`, `rtxcfg.py --set <option> <value>` | the add-on's live state; a Remix option set live (none can be read back) |
| `python deploy.py` | the add-on and mod into an install as real files (game closed; `<PREFIX>_GAME` names it, the PoC by default) |
| in the game's console: `rtx_look_hash`, `rtx_find_hash <hash>`, `rtx_dump_all_hashes [part of a hash]` | the live hash under the crosshair, a hash's material, all tracked hashes |

This repository's GMod MCP server (`tools/gmod_mcp`, tools `gmod_*`) also starts a test copy, runs Lua and takes
path-traced screenshots, for a quick look without the pipeline's drivers.

## Troubleshooting

Letters name the map's entry in `references/lessons.md`.

| Symptom | Cause and fix |
| --- | --- |
| The mod's log lines look normal, yet none of its replacements applies, not even a flat test colour | An `@` in a DDS file name (a texture's variant, `name@variant`) ends the USD asset path early and USD drops all of `materials.usda` without a message. Keep names to `A-Z a-z 0-9 _ . -`, check with `check_pack.py --mod <mod folder>`, restart (CF) |
| The whole mod does nothing | A new mod folder: restart or Rescan Mods. Or `mod.usda` left without its sublayers by `stock.py on` (`mod.usda.remaster` beside it: `stock.py off`). Or the debug module left `rtx.enableReplacementMaterials` False |
| One surface shows no change | Its hash is not the one the game uploads: another mounted copy of the texture, an LOD-clamped mip, an uncompressed format hashed as stored, an animated frame. Take the live hash. Or a mod folder that sorts earlier owns the hash |
| Solid-colour surfaces (enamel, painted walls, mirrors, car paint) unchanged, or right one day and wrong the next | The RTX fixes gave the material a render target of its own (`rtx_solidcolor_<material>_rt`), or the package's placeholder still stands in; their hashes are not stable. `gen_maptex.py` and the add-on's `mapTextures` (VP, FX, FA) |
| Replacements or tags missing for some players only | Texture Detail below High halves every texture without NOLOD, so its hash changes. RTX starts raise it (ADR 0425); tags need the flag (ADR 0426). Ask for the player's setting |
| Lamps glow whole, glass has no shadows, a texture is missing or casts none | The classic defaults list the texture as world-space UI, a particle or ignored; the API cannot take a list away: bind a tag (AH, GM, CC) |
| A colour constant does nothing | The input inherited the game's texture: author `diffuse_texture` empty (`@@`). Or a bound emissive texture overrides the emissive colour |
| Every texel of a material is transparent | `alpha_test_type = 0` means "never"; leave it out |
| Glass turns emerald | A refracting volume left open by nodraw faces: `thin_walled` |
| Windows or partitions an opaque blue or periwinkle sheet | A Refract shader has no colour texture and Remix drew its normal map: a glass material on the live hash (ST, CA) |
| Bubbles or a faint unlit film gone, or colourless spheres | It was made glass: use the emissive blend, `blend_type 6` (FA) |
| Additive layers all glow alike, a haze over everything | Remix never sees their `$color2`; bake the tint into the albedo (OD) |
| A panel or hologram in the air draws nowhere | The package filed it as a static decal: clear the category bit from the add-on (OD) |
| Water renders black | Source draws the floor under opaque water only into its refraction target: RTX Water, or the translucent flag on the water materials (PR) |
| Tiles 16x too large on arches and columns | `$seamless_scale`, which Remix ignores: unfold the faces offline (`unwrap_stretchy.py`, PR) |
| A smooth surface reflects specks or broken-up clouds | Roughness under about 0.03: an even 0.035 and no normal map (AG) |
| A polished floor reads matt white | Source's cubemap was stronger than a dielectric's 4 %: a fifth metallic (FA) |
| A surface near black, its albedo fine in the files | A tint above 1 overflows (debug view 23 shows it): take the texture out of DECAL_STATIC and bake the tint (L3) |
| Tinted surfaces too dark | The tint baked in and applied again live: don't bake it (L3) |
| A grain missing, or black-and-white blobs after the upscale | `$detail` is a pass Remix never sees: bake it in before the AI; a strong grain comes from a scan instead (L3) |
| One material's pattern on every surface, or black with orange blocks | A `$detail` that belongs to one material baked into a shared texture (TH), or a detail texture that makes Remix draw the lightmap: strip it at run time (`noDetail`, FX) |
| A tiling texture's stripe or edge repeated halfway down | `oai_tex.py --prepare` without its first pass: step 7's order (FK) |
| A re-prepared texture unchanged in the build | `ai_tex.py` skipped its job: delete that `done.json` |
| Rebuilt materials do not show in the running game | Restart it before judging (FK, AH) |
| A floor blurry at a distance, sharp up close | Streaming left it at a low mip: preload it |
| A dark navy line along kerbs and rims | A model's lip floats over the floor and the slot is shadowed: `gen_skirts.py` (L3) |
| A few leaf cards blown out white | Check stock first: the runtime's two-sided cards (OF). Lavender ones: a grey scattering albedo (L3) |
| Outdoors night-dark at noon, a black sky with dark arcs | The map packs its own skybox textures, which no list marks as sky: mark them from the add-on (GM) |
| No sun shadows anywhere, or a slab of terrain or a miniature city overhead | The 3D skybox room drawn whole at its real place (CF, BM). The package leaves it out since 2026-12-22 (`rtx_patch_hide_skybox_room 1`); before that `<prefix>_vis pvs` leaves it out, or `r_3dsky 0` and its props hidden; draw it at true scale |
| The RTX sky where the map's own sky should be | A change of any `nativeloader_sky_*` setting counts as the player taking the sky over; test helpers do it: `--keep-sky` (OD, FX) |
| Lights and exposure do not follow the place | No visibility cluster without NikNaks: use `RTXMap` |
| Switched-off lights still glow, or a wall switch changes nothing | One texture for both states: a tag from the server (BM). No server code follows the named light entities (GA) |
| A pole or street light lights nothing | The light sits inside the closed lamp head: hang it just under (BM, BO) |
| Glowing white sticks outdoors, a glowing disc in a pool | Particle rain (`func_precipitation`): remove it (GM). An additive bubble layer: leave it out (VP) |
| A flat 100 ms at every camera | The engine's clamp, not a measurement: count by wall clock (FA, ST) |
| 40-170 ms a frame, the GPU a quarter busy | Thousands of props: cull them (FA, GM). Or the light updater runs: look for the add-on's `created` line (MH) |
| Every view slower by the same share | Another program on the GPU (`nvidia-smi`): compare stock and remaster back to back and report ratios; it never blocks the test |
| Rooms next door missing from reflections and bounce | PVS culling on the client or the server (step 14) |
| Meshes missing under RTX | `tools/qa/oversized_groups.py <model.mdl>` says whether a big mesh is drawn (FA) |
| A Lua mesh is invisible to Remix | Drawn in `PostDrawOpaqueRenderables`: use `PreDrawTranslucentRenderables` |
| Crash on every map change, or `VK_ERROR_DEVICE_LOST` after a material edit | A world material changed in the `ShutDown` hook (PR), or `Material:SetVector` right after a camera cut (L3): leave map materials alone there |
| "You have enabled r_3dsky" at the map's load | The map's own `lua_run`: replace its code in the add-on's `EntityKeyValue` hook (BM) |
| A changed default never reaches an install | An archived convar keeps its saved value: rename the convar |
| The PoC session draws, but nothing is path traced | `poc_session.py run` without `--addons` starts with `-noaddons` |
| The drivers find no game window | It runs on another desktop, or `game.py` knows only `gmod.exe`; the public build is `gmod_win64.exe` |
| "console message not accepted" | The game is loading, reloading models or has lost its device: wait once, then check it is alive |
| A tour's black frame, a stopped tour or a picture of the user's screen | A window capture of a black frame fell back to a screen grab: use the newest `game.py`; without RTX use the engine's `jpeg` (AA, FX) |
| The game ends seconds after `jpeg` | The map underflows the material system's stacks: capture the window (ST) |
| A loader skips the package: its manifest is "larger than 1048576 bytes" | Loaders before 1.1.0 read 1 MiB, about 5,700 files (1.1.0: 4 MiB): `pack_mod.py`'s short names, or the textures in `.usdz` archives (workshop-content-pack's `texture_archives.py`, ADR 0340) |

## Done criteria for a map

- Every camera shot after the last build, no artifact left unexplained; the user saw the gallery and the pairs against
  the original and stock RTX. An outdoor map also at golden hour, dusk and night, under the player's own sky settings,
  with the night lights' cost measured; at noon the sky straight up is the sky.
- The exposure of each place against the original's frames, median and spread, after the last tone change.
- Hash coverage: predictions matched live, live hashes added, solid colours given back, textures left to Remix and why,
  and the replaced textures no live hash confirmed (drawn and checked, or named).
- With OpenAI's colours: every kept tiling layout counted as `band`, and `band_audit.py`'s list looked at; the cost.
- A frame-time table, stock against remaster in one session, median and slowest camera, with the noise and the kind of
  start; the lights' cost.
- Load time from the `map` command; the `created` line there and no Lua errors.
- A start with `-nonativeloader` on the map: no line of the add-on, no setting changed.
- Unloading the map puts back every Remix option, engine setting and sky setting it changed.
- No generated client Lua file over 64 KB compressed: a server refuses to send it, so a player who joins with another
  version of the package goes without (ADR 0418; gm_fork's `skybox.lua`).
- The doc page written in the fork, the licence of the derived textures stated.
- The package, if one was asked for, checked and run alone on the PoC; the ten Workshop screenshots sent; an upload only
  if the user asked for one, recorded in this repository's `docs/handover` and `CHANGELOG.md` when they ask for that.
