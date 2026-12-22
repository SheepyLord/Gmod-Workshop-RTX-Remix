---
name: mmd-remix-pbr
description: Make, tune, A/B-test and package RTX Remix PBR materials for an MMD/PMX character in Garry's Mod RTX with the bundled rpai tool (AI upscale, normal, roughness, metallic and emissive maps, material classes rasterised into UV space, anime-safe face and eye rules, live Remix texture hashes, a hot-reloaded ai_pbr mod, scripted AABB captures). Use it when a Model Hotloader import or a compiled character add-on should get or change PBR, when the task mentions rpai, ai_pbr, PBRify, Remix texture hashes, a per-model preset, a character's cloth, metal, hair, skin, face or eye look under path tracing, an in-game before/after or A/B of a character, an 8 GB variant, or packaging a character's maps. First decide whether the RTX package already covers the need (imported game PBR from a game rip's own maps, steady eye whites, painted shadows, solid hair). Not for maps (remix-map-pbr) or Workshop uploads (workshop-content-pack, which uses this skill's export and staging scripts).
---

# MMD character PBR for RTX Remix (Garry's Mod RTX)

rpai turns an MMD character's diffuse-only sheets into Remix PBR materials and loads them into the running game. It
upscales each albedo with PBRify, makes normal and roughness maps, sorts every PMX material into a class (cloth, metal,
skin, face, iris, ...) and rasterises the classes into texture space, because MMD sheets are shared atlases. It writes
`over "mat_<HASH>"` layers into `rtx-remix/mods/ai_pbr`, keyed by the texture hashes the game reports.

- `tool/`: the code, the presets, and [tool/README.md](tool/README.md) with every setting and option.
- [references/runtime-notes.md](references/runtime-notes.md): paths, hashes, the RTX package's character features, imported
  game PBR, what the runtime reads. [references/standards.md](references/standards.md): the class values and their evidence.
  [references/testing-protocol.md](references/testing-protocol.md): captures and measurements.
  [references/texture-review.md](references/texture-review.md): reviewing a new character.
- The canonical copy of this skill is `skills/mmd-remix-pbr` in the native loader repository. An installed copy lies in
  `%USERPROFILE%\.claude\skills\mmd-remix-pbr`; `skills/README.md` there ("Keeping them current") says how the two are kept
  alike.

## Rules (the user's)

- **Measure; do not eyeball.** Report differences with a noise floor, patch values and detail kept.
- **A standard changes only with full-body evidence and the user's decision**: an AABB, then options. If none is accepted,
  the original RTX Remix look comes back.
- **Body skin changes are made and applied only when the user asks**: skin-class overrides, the model's own body normal map
  on skin, subsurface scattering, de-lighting, skin texels on shared sheets, recolouring. Never propose them as part of
  other work, and never leave one applied after a test the user did not accept. A tested look that is not kept goes to
  `tool/presets/on_request/`.
- **Names: the character's own name only** (2026-11-08): see "Names".
- **Do not get stuck on side issues.** Note them, keep the evidence, move on.
- **Leave the setup alone.** Never write `rtx-remix/mods/!advanced_material_editor`, never touch Remix `user.conf`, ask
  before you edit `rtx.conf` or `dxvk.conf` and before you download anything. Do not close or restart the game the user
  works in; start your own test game only on `<PoC install>`, unless the user permitted more for this task. Restore every
  scene change you make, and only those.
- **Adult models:** aim test views at the surface under test. In local debug and AABB sessions keep screenshots whole, and
  never change morphs or parts to hide the model's base body. Images sent to the user and Workshop icons stay free of adult
  content.
- **Privacy:** read only your own session's part of the game's `console.log`; write no user account name into files
  (`%USERPROFILE%`). What goes into the repository names no imported character and no asset id: write `<character>`.

## Names

A model's recorded name is the character's own name as the user uses it, never a source folder's or PMX's name with its
tags. It covers Model Hotloader display names, package names, folders and slugs (`pbr_<name>`, `mmdhl_<name>`,
`<name>-rtx`), titles, bodygroup presets you name (`Default`), a preset's `doc` (the clean name first), `mod.usda` texts,
reports and READMEs. Ask when unsure which name the user uses.

Refused tags: a game or franchise (鸣潮, 星穹铁道, 原神, HSR, WuWa, `[Arknights]`), a version or edition (`2.0`, `v1.2`,
`合体7`, a number after the name), an author (`by_<author>`, `Tda式`), a rating or format (`R18`, `NSFW`, `MMD`, `PMX`), any
bracketed tag, and in display names pack words (`RTX`, `PBR`). `scripts/model_names.py` holds the rule;
`hotloader_export.py`, `stage_pbr_mod.py` and `package_characters.py` refuse a tagged name before they write anything.

rpai's **model key** (`<English name without tags>_<asset id's first 8 digits>`, `rpai status`) is an internal identifier for
work folders, presets and layer files: never present it as a name.

## Before you start: is rpai the right tool?

The RTX package (Workshop 3829070317) does some character work in every RTX session
([runtime-notes.md](references/runtime-notes.md)):

| The need | Already handled by | Use rpai when |
|---|---|---|
| PBR for a game rip whose folder holds the game's maps (Wuthering Waves `_N`, Endfield `_N`/`_P`/`_E`, Silver Palace `_N`/`_MRA`) | **imported game PBR**: converts the game's maps by itself; RTX Remix tab, Rendering > Imported game PBR shows and changes the choice per texture | the user wants more than the game maps give, or that page shows sheets without maps (an import with no recorded source folder, a sheet the modeller atlased). `scripts/wuwa_maps.py` and the keys under "Contrast and patterns over a game's maps" (tool README) build on the game's maps |
| Steady eye whites | the companion's eye whites (Rendering > Eye whites: automatic, a chooser, a brightness slider) | the user wants rpai's face standard (iris, catchlight, eye white) |
| Dark bands from painted shadows (目影, 发影); hair with notches from the alpha test | the companion leaves the shadows out and draws the hair solid | never for these |

An authored layer wins over the package's own materials for every hash it covers: rpai's material for a sheet replaces the
game-map material. Check the page before you publish over a game character, and tell the user which sheets change hands.

## Setup check

```powershell
& "<skill>\tool\rpai.cmd" doctor
$py = "$env:USERPROFILE\.rpai\venv\Scripts\python.exe"     # for the scripts in scripts\
```

From Git Bash: `PYTHONPATH="<skill>/tool" "$HOME/.rpai/venv/Scripts/python.exe" -m rpai doctor`. The doctor checks torch
with CUDA, the PBRify weights, the Remix Toolkit's NVTT exporter and whether the game answers. No venv: `tool/setup.ps1`
creates it and downloads the weights (ask first). Keep `RPAI_HOME` on a short path.

## Workflow for a character

1. **Scope.** The PMX path, the character's name as the user uses it, the textures in scope, and the style: the defaults, or
   `presets/aggressive.json` with the values most characters use (standards.md, "Class table").
2. **The game.** The character is spawned in the running game and has loaded. With several games running pass `--game-root
   <game>` to every command. For a **compiled add-on** find its model path (`GetModel()`) and pass `--mdl <path>` once.
3. **Hashes.** `rpai hashes "<pmx>"`. Live hashes count; predicted ones are a guess. For hidden parts: `& $py
   scripts\reveal_hashes.py --game-root <game> <asset id8> <material count> "<pmx>"` shows them, runs `rpai hashes` and hides
   them again. List what stays predicted (parts a morph hides, painted shadows).
4. **Texture review** of a new character ([texture-review.md](references/texture-review.md)): game maps first, the class of
   every material, what every sheet holds. Write the per-model preset `tool/presets/models/<model key>.json`:

   ```json
   {
     "doc": "<character> (<pmx>, <source folder>), reviewed <date>: what each part is and why.",
     "include": ["../aggressive.json"],
     "presets": {"_materials": {"38": "metal", "45": "gem"}},
     "regions": [{"texture": "衣.png", "within": ["cloth"], "class": "metal",
                  "hue": [28, 58], "sat": [0.30, 1.0], "val": [0.50, 1.0], "doc": "gold trim"}],
     "textures": {"丝袜.png": {"max_size": "source"},
                  "衣.png": {"normal_map": "衣 normal.png", "presets": {"cloth": {"rough": 0.6}}}}
   }
   ```

   Every key is in the tool README, "Settings"; rpai stops at one it does not know and names the nearest. Body skin settings
   never go in on your own initiative. Write paths under the user's profile as `%USERPROFILE%\...`.
5. **Generate.** `rpai generate "<pmx>"`, at full speed, also beside the user's game (2026-12-07: no `--tile`, no memory
   caps). The first run takes minutes; the AI outputs are cached, so re-tuning takes seconds. One AI stage at a time: look
   for other `-m rpai` processes first. Look at `work/<key>/preview.jpg`, the class masks and `classes.json`.
6. **Publish.** `rpai publish "<pmx>"`; the runtime reloads in about a second and logs nothing, so check in the game. Never
   two publishes at once. A brand-new mod folder needs "Rescan Mods & Reload USD Stage" once (Alt+X > Enhancements > Loaded
   USD Files; the user's click) or a restart of your own test game. `rpai run` does steps 3, 5 and 6.
7. **Show the result.** `rpai compare "<pmx>"` for a before and after from the user's camera; for tuning or a standard the
   AABB rig (`scripts/abtest.py`). Quote every change against the noise.
8. **Iterate** on the per-model preset. It merges after `--settings` and wins.
9. **After a game restart and before packaging** run `rpai hashes` again with the model spawned.
10. **The same PMX imported again** under a new asset: the key that sorts first wins every shared hash, so remove the old
    layer (tool README, "Remaking a layer").

## Standards (evidence: [standards.md](references/standards.md))

- **Materials:** cloth 0.78 / normal 1.44, leather 0.42 / 1.12, stockings 0.55, rubber 0.22, hair 0.40, metal 0.28 with
  metallic 1, gem 0.05. The aggressive style pushes them and never touches skin or faces.
- **Gold type per character:** painted gold polished mirrors a dim room as dark bronze, so it gets a satin metal
  (0.30-0.36), `"f0": 0.74` where it should keep its brightness; bright silver and tiny jewellery stay polished. Measure the
  metal's reflectance on the mesh.
- **Face and eyes:** face and mouth 0.60, flat; lashes, brows and eyeliner 0.85; eye white 0.25, iris 0.06 and catchlight
  with a little emission that follows the scene's light.
- **Body skin: left as Remix renders it.** On a shared sheet: roughness 0.7, flat, original colours.

## Commands

| Command | What it does |
| --- | --- |
| `rpai run "<pmx>"`; `hashes`, `generate`, `publish`, `compare`, `remove` | all three steps; single steps |
| `rpai status`, `rpai doctor` | published models; the installation |
| `--mdl models/.../x.mdl`, `--asset <id8>` | a compiled add-on; this import for the PMX |
| `--only "衣.png,髪.png"`, `--force` | some textures; redo the AI stage too |
| `--settings f.json` (repeatable), `--no-prune` | extra settings; keep old DDS (variants) |
| `--emissive-intensity 0.7`, `--emissive-adaptive-intensity 25` | eye emission, at publish |
| `--max-size 2048`, `--upscaler span`, `--mod <name>`, `--game-root <dir>`, `--no-live` | size cap; the fast upscaler; another mod folder; which game; no query to the game |
| `scripts\abtest.py bones\|capture\|metrics` | the AABB rig |
| `scripts\reveal_hashes.py` | hidden parts' hashes |
| `scripts\wuwa_maps.py`, `scripts\ue_toon_maps.py` | a game rip's own maps as rpai's inputs |
| `scripts\bake_morph.py` | a copy of the PMX with an outfit morph applied, which the game cannot play |
| `scripts\recolour_skin.py`, `scripts\even_albedo.py` | recoloured albedos, on request |
| `scripts\set_adaptive_emission.py` | the eye emission of a pack that is published already |
| `scripts\package_characters.py` | characters for reuse in a folder |
| `scripts\hotloader_export.py`, `scripts\stage_pbr_mod.py` | a Workshop pack's inputs (workshop-content-pack) |

Each script has a `.md` beside it. Run them with `$py`.

## Publishing for 8 GB GPUs

The RTX package's minimum is 8 GB of VRAM and 16 GB of RAM (ADR 0101). Characters for players with such cards are generated
with the cap and published into a mod of their own:

```powershell
rpai run "<pmx>" --max-size 2048 --mod ai_pbr_2048     # the flag on publish alone does not resize earlier maps
```

- A sheet's `max_size` in the preset (`"source"` too) lifts the cap: check it first, and check that the packaged DDS are at
  most 2048 px.
- Keep each size in its own mod: publishing prunes unused DDS there. Stage and package from it (`--src ...\ai_pbr_2048`,
  `--mod ai_pbr_2048`). Two variants override the same hashes: install one.
- Costs with all mips: BC7 albedo or BC5 normals 21.3 MiB at 4096 against 5.3 at 2048; BC4 roughness 10.7 against 2.7.
- A character's maps load at its first draw and take VRAM while it is drawn; undrawn ones give way under pressure. That does
  not make a 4096 pack cheap for an 8 GB card.

## Packaging

- **For the Workshop** follow the workshop-content-pack skill. This skill gives it `scripts/hotloader_export.py` (Model
  Hotloader's own export through the game, always a Workshop package, never a demo pack) and `scripts/stage_pbr_mod.py`
  (only the DDS the layers reference, SHA-checked).
- **For reuse** in a folder the user names: `scripts/package_characters.py` (a drop-in mod, each character's maps, AI cache,
  settings and previews, a copy of the tool).

## Troubleshooting

| Symptom | Cause and fix |
| --- | --- |
| rpai stops with `unknown key` | A slip in a settings file, or a preset made for a newer rpai: it names the file, the class, the key and the nearest known one |
| A texture shows no change in the game | Its hash is predicted or stale: show the part, `rpai hashes`, `rpai publish`. Or another layer wins a byte-identical sheet (publish prints a note), or the player's material editor covers it |
| A game character's sheet lost its game-map look after a publish | rpai's layer owns that hash now. For the game maps again: `"original": 1` for every class on that sheet in its `presets`, then `generate` and `publish` |
| "the game window did not accept the console message" | The game loads or hangs. Wait once; `hashes` falls back to earlier live hashes. Do not loop or restart it |
| Eyes or skin look grey in the sockets | Path tracing: eye emission handles the eyes, skin stays original by decision. Check `nativeloader_eye_white_brightness` |
| A part is invisible though its flags say visible | A material morph hides it: the user's setting |
| A dark band over the eyes is gone, a shadow part has no live hash | Painted shadows are not drawn in RTX sessions: expected |
| A sheer panel looks torn, a see-through trim comes out in patches | Its alpha: tool README, "Sheer parts drawn wrong" |
| A thin crease along UV seams | Maps from before 2026-10-25: `generate` again |
| A compiled model turns almost invisible after publish | Its VMTs cut at alpha 0.5 and the PMX's images carry a mask in alpha: point the PMX at RGB copies (tool README, "Compiled models") |
| "doesn't fit into STAGING memory" in the Remix log | Harmless, for sheets over 96 MB |
| WinError 206 while torch loads | The venv lies on a long path |

## Done criteria for a character

- `rpai status` lists the model, and the change was checked in the game.
- A compare or AABB result with numbers was shown to the user.
- Textures with only predicted hashes are named, with the reason.
- For a game character: which sheets rpai's layer took over from imported game PBR.
- Every decision is in the per-model preset's `doc`; a changed standard also in `references/standards.md` and
  `classify.py`'s comments.
