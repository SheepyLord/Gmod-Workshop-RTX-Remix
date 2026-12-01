# Agent skills

Skills are folders an agent loads when a task matches: a `SKILL.md` (YAML front matter with `name`
and a `description` that says when to use it, then the procedure), with `references/` for depth and
`scripts/` or `tool/` for the code the procedure runs. They are written for agents: an agent that never
saw the earlier sessions follows them to repeat the work.

| Skill | Use it to | Made from |
|---|---|---|
| [`mmd-remix-pbr`](mmd-remix-pbr/SKILL.md) | Give an MMD character (a Model Hotloader import or a compiled add-on) AI-generated PBR materials with the `rpai` tool: upscaled albedo, normal, roughness, metal and emissive maps keyed by live Remix texture hashes, hot-loaded into the game, checked with measured A/B (AABB) tests; per-character presets. Starts by checking what the RTX package already does (imported game PBR from a game rip's own maps, eye whites, painted shadows, solid hair) | Guinevere/Guinaifen, Firefly, Hyacine, Robin, Cyrene, Castorice, Kafka, Eldreda, Hiyuki, Evernight, March 7th (2026-10-24 to 10-31); Elyms, Jingliu, Ruan Mei, Topaz, The Herta, Saber, Fu Xuan, HuoHuo and the Firefly remake (2026-11-03 to 11-08); Denia (2026-12-01: fabric detail over a game's maps, outfits switched by UV morphs) |
| [`remix-map-pbr`](remix-map-pbr/SKILL.md) | Remaster a map for RTX Remix: extract its materials, classify them, generate PBR maps with AI, replace low-resolution textures and plants with CC0 photoscans, build the Remix mod (material overrides, lights, sky, mirrors, caustics), tour and compare it in game | gm_poolrooms RTX, Modern House RTX, Backrooms RTX (2026-10-26 to 10-29), lestnicha3 RTX (2026-11-08/09), gm_brmovie_complete RTX (2026-11-09), gm_csgoagency RTX with OpenAI-re-rendered textures (2026-11-18/19), cmdr_office_summer RTX with the OpenAI stage planned per texture and batched (2026-11-20) |
| [`workshop-content-pack`](workshop-content-pack/SKILL.md) | Pack a character (its Model Hotloader package and PBR mod) or a map remaster into a hidden Workshop item that the native loader deploys for players who subscribe to it; split a remaster too big for one item by map and fit each part under the limit (`fit_map_mod.py`); convert a map's old Astra RTX companion into a content pack (`astra_companion.py`); port a map's finished Remix mod from the classic RTXLauncher install, one folder or several, keeping what each hash showed (`port_classic_mods.py`); check a mod's nested and binary `.usd` layers (`usd_refs.py`); port another author's map mod, re-keyed from Remix's default XXH3 texture hash to the package's XXH64 (`rekey_mod_hashes.py`, `vtf_hash.py`) and fitted to one item (`fit_mod.py`), its roughness set by material and its lost grain put back when it looks like plastic (`retune_roughness.py`), or made again by material class in the map's style with every texture sized by where it shows on the map (`repbr_map_mod.py`, `map_usage.py`, `rules/`) | Guinaifen (3829348717), Robin (3829892354), Evernight and March 7th (3830769477); the Backrooms remaster in two items (3836505482, 3836505733; 2026-11-09); the Cathedral of Mercury and Korolevskiy Theater companions (3797839157, 3803057911; 2026-11-09); the Pool Day and Safehouse ports (3838671223, 3838671355; 2026-11-12, hidden); eleven ModDB map mods by skurtyyskirts and HamzaPOPO (2026-11-13); BigCity RTX, the user's item 3839835474, retuned 2026-11-14; Valley View Mall, Funkis and Country Estate RTX made again by class (2026-11-15, not uploaded) |

A character goes `mmd-remix-pbr` (make and verify the materials), then `workshop-content-pack` (ship
them). A map goes `remix-map-pbr`, then `workshop-content-pack`.

## Installing a skill

Claude Code reads personal skills from `%USERPROFILE%\.claude\skills\<name>\`. Link the folder there so
this repository stays the one copy (a junction needs no administrator rights):

```powershell
New-Item -ItemType Junction -Path "$env:USERPROFILE\.claude\skills\mmd-remix-pbr" -Target "<repo>\skills\mmd-remix-pbr"
```

Other agents read the `SKILL.md` directly: each skill names the files to read next. `mmd-remix-pbr` also
needs its runtime, which is not in the repository: a Python 3.12 venv with PyTorch (CUDA), the PBRify
weights (CC0) and the RTX Remix Toolkit's NVTT exporter, all under `%USERPROFILE%\.rpai` (`tool/setup.ps1`
creates it; it downloads, so ask first). Install the two character skills side by side:
`workshop-content-pack` runs `mmd-remix-pbr`'s export and staging scripts, and its `test_names.py` checks
that both skills' copies of `model_names.py` match.

## Rules every skill keeps

- **Measure, do not eyeball.** Before/after numbers with a noise floor (AABB), not impressions.
- **Names are the character's own** (the user, 2026-11-08): no game or franchise, version, author or
  rating tag in a display name, folder, package id, title or record (`Chisa`, not `鸣潮-千咲`; `Alf`, not
  `阿芙2.0`). `model_names.py` (in both character skills) enforces it in their scripts.
- **Model Hotloader packages are Workshop packages** (the user, 2026-11-21), no exceptions:
  `install: "workshop"`, never a demo pack. A demo pack leaves a player's own import of the same model alone,
  so it installs nothing where the models were imported already. `check_pack.py` refuses any other mode.
- **Leave the user's setup alone:** never edit Remix `user.conf`, ask before `rtx.conf` or `dxvk.conf`,
  never write into `rtx-remix\mods\!advanced_material_editor`, never close or restart a game the user is
  working in without their permission, and restore every scene change you make.
- **Downloads and uploads are asked for**, except what the project's standing permissions allow
  (AGENTS.md rule 5): Workshop test items are uploaded hidden and never deleted; making one public
  needs the user's go-ahead, and so does anything with unclear redistribution rights or adult content.
- **Derived assets keep their source's terms.** A map or model by another author stays local or in a
  hidden item unless its terms allow redistribution (Modern House's derived textures stay local).
- **No account names in files:** write paths under the user's profile as `%USERPROFILE%\...` (rpai
  expands it in per-texture settings).
- **Licences:** the skills and their scripts are this repository's (MIT). The map pipelines they
  describe live in the user's GPL-2.0 fork `garrys-mod-rtx-remixed`; the skills point to those scripts
  and never copy them.

## Keeping them current

A skill changes when a method or a standard does: update its `SKILL.md` (and the reference it points to)
in the same change, with the evidence, and say so in [CHANGELOG.md](../CHANGELOG.md). Every script keeps
a `<script>.md` beside it, as everywhere in this repository.

`mmd-remix-pbr` was first copied on 2026-10-31 from the user's installed copy
(`%USERPROFILE%\.claude\skills\mmd-remix-pbr`, a plain folder that character sessions edit). The two then
drifted: the repository gained C-16's adaptive eye emission (`set_adaptive_emission.py`, rpai's
`--emissive-adaptive-intensity`), the installed copy gained `rough_map`/`metal_map`, full-size
`mmd/tf/` textures, `reveal_hashes.py`, `ue_toon_maps.py` and twelve per-model presets
(2026-11-03 to 11-08). On 2026-11-08 the installed copy's changes were merged into this folder (a
three-way merge against the 2026-10-31 copy; the presets' paths under the user's profile rewritten as
`%USERPROFILE%`, their leading names cleaned by the naming rule). The installed copy itself was not
changed then; it has had C-16 since.

On 2026-12-01 the installed copy's changes of that day were copied here: fabric detail over a game's
maps (`normal_convention`, `ai_detail`, the class keys `normal_ai`, `grain`, `weave`, `weave_rough`,
`rough_max` and `rough_own`), `uv_morphs`, `scripts/wuwa_maps.py`, `scripts/bake_morph.py`, the testing
protocol's traps of a layer switched off and on, and Denia's preset, with the region rules' `mask` image
(2026-11-17) that her preset uses. The tests are
[`test_rpai_fabric_and_morphs.py`](../tools/tests/test_rpai_fabric_and_morphs.py.md). Only the installed
copy still holds 23 per-model presets (four of them the renamed versions of the presets removed here on
2026-11-11) and later revisions of `fu_xuan_19c0edc5` (2026-11-13) and `model_381e8c1b` (2026-11-25).
Replace it with a junction to this folder (above) once no character session is using it and those
presets are settled, and from then on edit only here.
