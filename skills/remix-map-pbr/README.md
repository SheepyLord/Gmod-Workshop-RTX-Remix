# remix-map-pbr: records

Read [SKILL.md](SKILL.md) for the procedure. This page records which maps were remastered, where each pipeline is and
what it added, and the limits of what this skill knows.

| File | What |
| --- | --- |
| `SKILL.md` | the user's rules, setup check, the workflow, standards, commands, troubleshooting, done criteria |
| `references/pipeline.md` | setting a new map up, every stage and script, recipe and light keys, the add-on |
| `references/remix-hashes-and-layers.md` | texture hashes, the mod's USD, what the runtime accepts, mod priority, tag textures, how a mod reaches players |
| `references/testing.md` | sessions on the test copy, cameras, tours, comparisons, frame times, a package alone, the Workshop screenshots |
| `references/lessons.md` | what went wrong on each map: symptom, cause, fix, date |
| `references/game-assets.md` | the game's own weapons and spawnable items, without a map |

## Where the pipelines live

In `<fork>`, the clone of the user's fork `SheepyLord/garrys-mod-rtx-remixed` (GPL-2.0): the test gate's
`NL_FIXES_CLONE` names it, and the `.git` file in any `out\worktrees\<name>-rtx` of this repository's main checkout
points into it. `<map work>` is the folder `nl` on the overflow drive
([docs/ENVIRONMENT.md](../../docs/ENVIRONMENT.md)). This MIT repository holds a description of them and none of their
code. Each map has a branch of its own, local and never pushed (gm_poolrooms' excepted), with:

- the pipeline in `source/<map>_rtx/tools`, the add-on in `garrysmod/garrysmod/addons/<map>_rtx`, the mod in
  `garrysmod/rtx-remix/mods/<map>_rtx` and the write-up in `docs/<MAP>_RTX.md`;
- git-ignored beside it, only in the worktree: the extracted map (`map_extract/`), the intermediates and measurements
  (`work/`), the mod's textures.

`git -C <fork> worktree list` says where each is checked out: since Vacation Pool (and for Site 19) `<map
work>/<name>/rtx`, with the session scripts in `<map work>/<name>/helpers` and the package in `<map
work>/<name>/package`; from gm_csgoagency to Garry's Mall 2 this repository's `out\worktrees\<name>-rtx`; the earlier
ones `<fork>/.claude/worktrees/<name>`. Git still has those last ones under the clone's earlier place and calls them
prunable: read them with `git show <branch>:<path>` or as plain folders, and never run `git worktree prune` there.

The set-up script for a new map is `<map work>/mapkit/new_map9.py` (`references/pipeline.md`, "Starting a new map").

## The maps

In the order they were made. "Item": the package was uploaded to the Workshop; visibility, the page and Required Items
are the user's.

| Map (its Workshop id) | Branch, tip | Result | What its pipeline added |
| --- | --- | --- | --- |
| gm_poolrooms (2849511871) | `sheepylord/rtx-water-poolrooms` `fc478c0`, pushed up to `f28bd5a` | in the RTX package (`packages/fixes`) | a tile sheet rebuilt procedurally, `$seamless_scale` faces unfolded, tags, RTX Water |
| gm_br_complex, gm_br_pitfalls (2821179466) | `claude/rtx-remix-map-enhancement-bda9ac` `98d7682` | two hidden items, 3836505482 and 3836505733 | fixtures' flux, huge maps, PAS visibility |
| modern_house (3495468649) | `claude/modern-house-rtx` `e96ad7f`, never to be pushed | hidden item 3829275998 | light regions, mirrors, PVS-cover points, deploy and stock tools |
| lestnicha3 (3756151906) | `claude/lestnicha3-rtx` `f47063e` | item 3840675944 | the open air: night lights by the sun, `$detail` baked in, CC0 scans and plants, `gen_skirts.py` |
| gm_brmovie_complete (3761466972) | `claude/brmovie-rtx` `f192d67` | item; its authors ask to be contacted before anyone redistributes the map | lights that follow the map's switches, the 3D skybox at its true scale, `pack_mod.py` |
| gm_construct, gm_flatgrass (Garry's Mod's own) | `claude/construct-flatgrass-rtx`; the pipeline uncommitted in its folder | item 3837739056 (gm_construct) and one for gm_flatgrass | a tag texture on every material |
| gm_csgoagency (1280291772) | `claude/csgoagency-rtx` `93132c3` | item 3842723143 | OpenAI's colours, scored (`oai_tex.py`); glass checked against its VMTs; diffuse layers; a stock mode Lua may switch |
| cmdr_office_summer (3395418601) | `claude/office-summer-rtx` `ae34016` | item | the OpenAI plan and reuse by hash, `desnow`, the player placed at each camera |
| gm_stelliferous (3450250071) | `claude/stelliferous-rtx` `0328ae6` | item | a fixed sky with an API sun, glow masks on any class, `anchor_cams.py`, window captures |
| gm_mallparking (2619660952) | `claude/mallparking-rtx` `0d9a79b` | item | standing water, realtime requests, `workshop_shots.py` |
| gm_fork (326332456) | `claude/gmfork-rtx` `fbde5b8` | item | the largest map size: `place_cams.py`, `times_tour.py`; kept bands (`banded_axes`, `band_audit.py`), `seed_ai.py` |
| gm_boreas (1572373847) | `claude/boreas-rtx` `35cce88` | item | the mapper's falloff, lights under closed lamps, painted steel, `selfillum_rects` |
| Half-Life 2 PBR RTX (no map) | `claude/hl2-pbr-rtx` `c0e27ae` | its 2K cut in the RTX package (`packages/hl2-pbr-rtx`) | inventory from the spawn lists, metal per texel, LOD-clamped hashes, `showroom.py` |
| atmospherichouse (2842137749) | `claude/athouse-rtx` `b9e40cd` | item 3849340171 | hashes checked against the classic defaults, lit tags, shine overlays and black window panels left out |
| gm_gmall_2 (3831489187) | `claude/gmall2-rtx` `eaa51ef` | item 3850281578 | AI by visibility, `gen_glass.py`, unlit pictures, sky textures marked, short packed names |
| Site 19 (rx_site19_cn_alpha, _beta, _gamma) | `claude/site19-rtx`; the pipeline uncommitted in its worktree | item 3850506859 | four maps and a server's props and characters, floors preloaded one by one, `.usdz` archives |
| gm_vacationpool (3645710552) | `claude/vacpool-rtx` `d6254dd` | item | BGR888 hashes, night-only lights, solid colours given back (`mapTextures`) |
| gm_abandoned_mall (2878375438) | `claude/abmall-rtx` `48277d5` | package | lights from the skin a fixture is placed with |
| gm_atmospheric_apartment (3109831894) | `claude/atapt-rtx` `2151864` | item | props counted by their placed skin, lights paled and merged, windows lit at night |
| gm_converted_apartment (3769887501) | `claude/convapt-rtx` `2a74009` | item | two maps in one package, Refract panes, fill lights left out |
| gm_flux2 (3603037872) | `claude/flux2-rtx` `46c6a89` | package | the original's look: `style_lock`, exposure by place, unlit surfaces |
| gm_gtav_mp_apa_06 (884391107) | `claude/gtaapt-rtx` `598ad59` | package | tone curves measured, `$selfillum` at its tint, a 3D skybox at scale 90 |
| gm_concretecity (3851938133) | `claude/concretecity-rtx` `7ebaacc` | item | Source's fog as volumetrics, the colour-correction table, detail sprites |
| gm_construct_renovation (3560386231) | `claude/construct-renovation-rtx` `b01396e` | item | exposure as a bias under the player's own sky, wall-bar lamps, lights by distance outdoors |
| gm_thermae (the user's) | `claude/thermae-rtx` `7bde7f9` | item | a weather of the map's own, RTX Water's profile, the far sea, RGB888 hashes |
| gm_frutiger_aero (the user's) | `claude/frutiger-aero-rtx` `6e2cc53` | item | recipes from the author's VMT settings, props culled, `gen_maptex.py`, RGBA8888 hashes, bubbles, sheets |
| gm_omv_dijiang (the user's) | `claude/omv-dijiang-rtx` `ddb66e5` | package | the game's own maps instead of AI, its light rig, clusters from `RTXMap`, holograms |

Hidden and uploaded items hold textures derived from other authors' maps: they stay as they are unless the user decides
otherwise.

## Limits

- **Numbers from one machine:** RTX 5090, Ryzen 9 9950X3D, 4K with DLSS, October to December 2026. Frame times measured
  before 2026-12-16 are higher than today's on maps full of props (ADR 0401).
- **Not measured:** the first maps' recipes, kelvins and grades were tuned by eye from tours and approved that way;
  since gm_flux2 exposure, colour and tone are measured against the original's frames.
- **Older pipelines were not mended** when a later one fixed something (`references/pipeline.md`, first table). The
  three oldest default to `GarrysMod_RTX_c`, which nobody may write to: always set their `<PREFIX>_GAME`.
- **Overlapping mods:** Remix takes a texture's first replacement in mod-name order, so remasters of maps that share
  content show each other's versions. The user accepted that.
- **Open question for the user:** gm_poolrooms' derived textures (the upscaled plaster, the ladder atlas) are in the
  pushed branch and the RTX package, while other maps' stay local.
