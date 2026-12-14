# The eye-white settings on a page of their own (2026-12-14)

The user's QoL comment, relayed by the coordinating session: "The eye-white material selection setting is currently at
the model outline tab, please give its own tab."

Branch `eye-whites-tab` from `main` `db4db6cc` (worktree `out\worktrees\eyw`). Package only: the companion's menu, its
guide and its translations. No decision record: a move in the menu, and nothing the settings do changed. 
Merged into `main` as `0d76e776` (replayed onto `eb1924d0`, a skill note pushed meanwhile) and published on
2026-12-14 at the user's "Merge and publish": `0.0.0-dev.20261214224300+e3f41b16` (Steam: 3,509,011,452 bytes, 22:44 UTC).

## What changed for the player

- **RTX Remix > Rendering > Eye whites**, a page of its own (`nativeloader_eye_white_settings`, built in
  [`nativeloader_menu.lua`](../../companion/nativeloader/lua/autorun/client/nativeloader_menu.lua.md)), holds the three
  controls R10 and R12-D had put into Model outlines, in the same order and with the same help lines: **Steady eye
  whites for imported characters**, **Eye-white brightness** (0-200) and **Choose eye-white materials**. Its label is
  the guide's heading "Eye whites", which every catalog already translated (白目, 眼白, 눈 흰자, Blanc des yeux, Белки
  глаз).
- **Model outlines** keeps Hide outline meshes, Imported game PBR, Hide painted shadows and Solid hair.
- Garry's Mod sorts a group's pages by their label: in English Eye whites sits between Dynamic toolgun screen and
  Imported game PBR, a little above Model outlines; in French it is the first page of Rendu, in Japanese near the end.
- Unchanged: `nativeloader_eye_whites` (default 1), `nativeloader_eye_white_brightness` (default 100), the command
  `nativeloader_eye_white_materials` and its window, the saved choices in `data/nativeloader/eye_white_choices.json`.
  No code opens either page by its id.

**What stayed, and why.** The user named the eye-white setting. Imported game PBR, Hide painted shadows and Solid hair
are not eye-white settings, so they stay in Model outlines. The brief's "the outline tab with the outline settings
only" is read as "without the eye-white settings": giving those three a page of their own as well (a Characters page,
for example) would be another change, and the user's call. Imported game PBR also has its own page, Rendering >
Imported game PBR (the RTX fixes'); the checkbox in Model outlines is a second place for the same setting.

## The guide

- Five texts changed: the Rendering section's list (Model outlines' line, and a new line for Eye whites), the
  Characters page's Eye whites paragraph and its first step ("Open Rendering > Eye whites and click Choose eye-white
  materials."), and Troubleshooting's answer for a grey character or dirty eyes. Translated into the six languages by
  Claude with each catalog's own words for the pages and settings.
- The Characters page's picture of Model outlines (`model_outlines.jpg`, five badges, three of them on the eye-white
  controls) is replaced by `eye_white_settings.jpg`, the new page with three badges, made with
  [`guide_annotate.py`](../../tools/guide_annotate.py.md) from this round's 1920x1080 capture. No page showed the old
  picture any more, so it and its spec are gone ([`test_companion_guide.py`](../../tools/tests/test_companion_guide.py.md)
  refuses an unshown picture).
- [`guide_shots.lua`](../../tools/qa/guide_shots.lua.md): the `tab` set opens Eye whites after Model outlines; the
  `character` set's `model_outlines_character` view is now `eye_white_settings_character`.
- `python tools\companion_i18n.py update` also rewrote the `#:` source references that had gone stale since the last
  update (line numbers of files changed since then, the add-on catalogs' too); the texts and translations are otherwise
  unchanged apart from the five new and six dropped ones. A merge conflict in a catalog: take either side, run `update`
  again and check that the five translations are in.

No new Lua file reaches the package, so the render guard's bundled list is unchanged.

## Tests

- [`remix_settings_harness.lua`](../../tools/tests/remix_settings_harness.lua.md), new scenario `rendering_pages` (run by
  `test_remix_settings.py`): both pages registered in RTX Remix > Rendering, Eye whites right after Model outlines; Eye
  whites holds the switch, its help (naming the chooser below), the slider bound to `nativeloader_eye_white_brightness`
  from 0 to 200, its help and the button for `nativeloader_eye_white_materials`; Model outlines holds exactly its four
  settings; opening the pages writes nothing to Remix and changes no setting. On `db4db6cc`'s menu it fails with "the
  eye-white settings have no page of their own in Rendering".
- `test_companion_guide.py` (pages in every language, the picture against its spec and legend), `test_companion_i18n.py`,
  `test_companion_ui_i18n.py`, `test_companion_stability.py` and `test_player_body.py` (both run the menu file) pass.
- The gate, `tools\test.ps1 -Config Release` in the worktree: see [The gate](#the-gate).

## In the PoC

The PoC (the x86-64 build of 2026-11-12) was left as other sessions had left it: loader 1.0.5 and the local package
`0.0.0-dev.20261207qi3`. A package built from this branch carries loader 1.1.0's update, which the RTX client module
approves by itself in the main menu (ADR 0394), so deploying it would have changed the PoC's loader at the quit. The
deployed package's `nativeloader_menu.lua` is byte for byte `db4db6cc`'s, so instead a temporary add-on, `zz_eyw_dev`,
loaded this branch's file after it; it first put back the function the deployed file's
`spawnmenu.AddToolMenuOption` wrapper wraps (found among the wrapper's upvalues), so no page was prepared twice (console:
`NL_EYW dev menu: wrapper restored true true`). The driver held the shared lock `out\r10\poc.lock`, backed up and put
back `cfg/client.vdf` and `cfg/server.vdf`, and removed the add-on after each run. Scratch driver and probes:
`out\worktrees\eyw\out\eyw` (`poc_eyw.py`, `probe_uhd.lua`); evidence in `out\eyw\shots\eye-white-page`. A field game
of another session (3840x2160) ran meanwhile and was left alone.

- **1920x1080, gm_construct, RTX on**: the guide's `tab` set opened every page of the tab (15 views, `NL_RECT` lines for
  each control), no Lua error. Rendering lists Eye whites; Eye whites shows the switch, the help, "Eye-white
  brightness" on its own line above the slider at 100 (the long-label line every RTX page gets), its help and the
  button; Model outlines shows its four settings. The guide's new picture is cut from this capture.
- **3840x2160 with GUI Scaler** (the user's Workshop add-on at the field's settings, multiplier 1, so twice the 1080p
  size; extracted from the user's Workshop folder into a second temporary add-on): both pages scaled as the rest of the
  tab, with the PoC's own spawn-menu divider (a narrow tool column, so the help lines wrap on every page alike).
- **French and Japanese** (`nativeloader_language`, put back afterwards): the page is "Blanc des yeux" under Rendu and
  "白目" under レンダリング, its controls and the button translated, Model outlines ("Contours des modèles") without
  them. Right after the language switch GUI Scaler rescaled the rebuilt spawn menu only a moment later, so two of these
  views show it unscaled: GUI Scaler's timing, the same on every page.

Screenshots of both pages, at 1080p and 4K with French and Japanese, are in the coordinating session's notes folder
(`eye-whites-tab-1080p.png`, `eye-whites-tab-4k-guiscaler-fr-ja.png`) and in `out\eyw\deliver`.

Not checked in a game: the branch's whole package deployed (for the reason above), and the guide's new texts in the
game's guide window (the guide harness opens every page in every language).

## The gate

`tools\test.ps1 -Config Release` in `out\worktrees\eyw`, 2026-12-14: "All checks passed." Repository conventions OK;
CTest 64 of 64; Python: gmapack 29 and steam 29 (one skipped each), tools 2903 (15 skipped). In the warm-up build
before it (`tools\build.ps1 -Config Release`, the same tree) `nl_tests_faults_legacy`, a loader fault-injection test
this change does not touch, failed once ("interrupted before change 36") and passed in the gate.
