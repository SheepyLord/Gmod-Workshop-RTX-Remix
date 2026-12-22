# Agent skills

A skill is a folder an agent loads when a task matches it: a `SKILL.md` (front matter with `name` and a `description` that
says when to use it, then the procedure), `references/` for depth, and `scripts/` or `tool/` for the code the procedure runs.
They are written for an agent that never saw the earlier sessions.

| Skill | Use it to | Its record |
|---|---|---|
| [`mmd-remix-pbr`](mmd-remix-pbr/SKILL.md) | Give an MMD character (a Model Hotloader import or a compiled add-on) PBR materials with the `rpai` tool: AI upscale, normal, roughness, metal and emissive maps keyed by live Remix texture hashes, loaded into the running game and measured with A/B captures. Starts with what the RTX package already does for characters | [standards.md](mmd-remix-pbr/references/standards.md): the values and their evidence |
| [`remix-map-pbr`](remix-map-pbr/SKILL.md) | Remaster a map for RTX Remix: extract and classify its materials, make PBR maps, build the Remix mod and the map's add-on (lights, sky, exposure, mirrors, water, visibility), tour, compare and measure it in the game, package it; also the game's own weapons and items | [README.md](remix-map-pbr/README.md): every map and its pipeline; [lessons.md](remix-map-pbr/references/lessons.md): what went wrong, by symptom |
| [`workshop-content-pack`](workshop-content-pack/SKILL.md) | Build, check, upload and update a pack the native loader deploys from the Workshop: a character, a map remaster (split or archived when it is big), a finished map mod from a classic install or another author, an old Astra companion | [README.md](workshop-content-pack/README.md): the items; [pitfalls.md](workshop-content-pack/references/pitfalls.md): what goes wrong |

A character goes `mmd-remix-pbr`, then `workshop-content-pack`; a map goes `remix-map-pbr`, then `workshop-content-pack`.

## Installing a skill

Claude Code reads personal skills from `%USERPROFILE%\.claude\skills\<name>\`. A junction there keeps this repository the
one copy and needs no administrator rights:

```powershell
New-Item -ItemType Junction -Path "$env:USERPROFILE\.claude\skills\<name>" -Target "<repo>\skills\<name>"
```

Not for `mmd-remix-pbr` while its installed copy is a folder of its own (below). Other agents read the `SKILL.md` directly.
`mmd-remix-pbr` also needs a runtime that is not in the repository (a Python venv with PyTorch, the PBRify weights, the
Remix Toolkit's NVTT exporter): `tool/setup.ps1` creates it under `%USERPROFILE%\.rpai` and downloads, so ask first.
`workshop-content-pack` runs `mmd-remix-pbr`'s export and staging scripts: install the two side by side.

## Rules every skill keeps

- **Measure, do not eyeball:** numbers with a noise floor, not impressions.
- **Names are the character's or the map's own** (the user, 2026-11-08): no game, version, author or rating tag in a display
  name, folder, package id, title or record. `model_names.py`, the same file in both character skills, enforces it.
- **What is committed here names no imported character** and no asset id: write `<character>` (the user, 2026-11-16; the
  repository is public). Linlong, who ships with the RTX package, is the exception.
- **No account names and no absolute local paths:** `%USERPROFILE%`, `<field install>`, `<PoC install>`, `<models>`
  (AGENTS.md rule 10).
- **Leave the user's setup alone:** never edit Remix `user.conf`, ask before `rtx.conf` or `dxvk.conf`, never write into
  `rtx-remix\mods\!advanced_material_editor`, never close or restart a game the user works in without their permission, and
  restore every scene change you make.
- **Ask before downloads and uploads**, except what the standing permissions allow (AGENTS.md rule 5): test items go up
  hidden and are never deleted; making one public needs the user's go-ahead, and so does anything with unclear
  redistribution rights or adult content.
- **Derived assets keep their source's terms.** What is made from another author's map or model stays local or in a hidden
  item unless its terms allow more.
- **Licences:** the skills and their scripts are this repository's (MIT). The map pipelines live in the user's GPL-2.0 fork
  `garrys-mod-rtx-remixed`: the skill describes them and copies none of their code.

## Keeping them current

- **A skill changes with the method:** update the `SKILL.md` or the reference it points to in the same change, with the
  evidence, and cut what it replaces. Check a command against the code before you write it down. Every script keeps a
  `<script>.md` beside it.
- **The changelog is for players:** `CHANGELOG.md` is posted as the Workshop's change note, and players see nothing of a
  skill. Leave skills out of it, or give a big change one short line.
- **Tests:** `tools\test.ps1` runs those in `tools/tests` (`test_rpai_*`, `test_mmdhl_pack_props`, `test_check_pack_*`,
  `test_texture_archives` and others). It does not run `workshop-content-pack/scripts/test_*.py`: run them after a change
  there (`test_repbr_map_mod.py` and `test_retune_roughness.py` use the GPU).
- **`mmd-remix-pbr` exists twice.** The user's installed copy is a plain folder that character sessions edit and run, and
  rpai reads a per-model preset only from the folder it runs from. What changes there is reviewed and brought here; the
  installed copy itself changes only at the user's word. It holds presets that are not here, because their file names and
  texts name characters: replacing it with a junction would lose them. To see what differs:

  ```powershell
  git diff --no-index --stat "$env:USERPROFILE\.claude\skills\mmd-remix-pbr" skills\mmd-remix-pbr
  ```
