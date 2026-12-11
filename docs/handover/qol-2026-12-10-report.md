# QoL round of 2026-12-10: the Model Hotloader's library, the MMD flashlight, the sky, the PBR note, Edit Bones, ARC9

The user's ten requests of 2026-12-10, given to this side session by the coordinating session ("Address a few QoL
improvements and bug fixes, some tasks are minor UI modification, run Sonnet subagents if needed. Please coordinate
PoC and session usage with other Claude sessions."). Branch `qol-2026-12-10` from `origin/main` `b8320937`, worktree
`out/worktrees/q10`. The user's screenshots are kept in the main checkout's `out/qol-2026-12-10/user-shots/` (not
tracked). Merged into `main` and published on 2026-12-11 at the user's word ("please merge everything that does not require a loader update"),
with the other branches of those days.

Items 1, 2, 4, 5, 6 and 10 were coded by three Sonnet subagents from briefs of this session (one for the Model
Hotloader's library, one for the companion, one for the MMD player), each reviewed here; items 3, 7, 8 and 9 were
investigated and fixed here.

| # | The user's words (shortened) | Result |
|---|---|---|
| 1 | Model size in metres in the Hotloader menu | Done ([ADR 0380](../decisions/0380-the-hotloader-library-keeps-each-tabs-place-a-users-folder-and-heights-in-metres.md)) |
| 2 | Switching the top bars resets the selection and folder view | Done (ADR 0380) |
| 3 | "Failed to initialize bone manipulation widget" on Edit Bones | The game's entity limit; the reason now said ([ADR 0383](../decisions/0383-edit-bones-says-why-it-could-not-start.md)) |
| 4 | The MMD player's RTX light also in the RTX Remix tab, settings connected | Done ([ADR 0381](../decisions/0381-the-mmd-flashlight-in-the-rtx-remix-tab.md)) |
| 5 | Day length up to 24 hours | Done |
| 6 | The user's folders under a "Users" category | Done (ADR 0380) |
| 7 | ARC9 MP5's first-person model drawn in the wrong order | Cause found and reproduced; fixed for every add-on ([ADR 0385](../decisions/0385-path-tracing-through-the-view-models.md)); the trigger in the user's session not identified |
| 8 | ARC9's UI icons do not render | Fixed ([ADR 0384](../decisions/0384-arc9-icons-drawn-with-gmods-own-material.md)) |
| 9 | Half a minute of lag at the first magnified scope; the AUG's scope black | The black lens: same cause as 7, fixed (ADR 0385). The lag: seen in 2 of 6 sessions (4-13 s), cause not found |
| 10 | A main-menu note on more Remix PBR resources, hideable for good | Done ([ADR 0382](../decisions/0382-the-pbr-note-again-more-rtx-remix-resources.md)) |

## Items 1, 2 and 6: the Model Hotloader's library

- **Height in metres** (`mmdhl/ui.lua`, `PANEL:Think`): the line under Model size reads "103% of original size ·
  height ≈ 64 units (1.58 m)". The importer puts a PMX unit at 0.08 m and a metre at 40.457 Source units (SCMI's scale,
  3.23656 units a PMX unit: `packages/model-hotloader/source/mmdhl/native/runtime.hpp`, `ScmiSourceUnitsPerPmx`), so
  metres are the units / 40.457. Static props keep units: their importers use 39.37 units a metre for glTF and Blender,
  FBX's own unit scale and a guess for OBJ (`props/import.cpp`, `props/blend.cpp`).
- **Each tab keeps its place**: a file-local `tabMemory` per tab (folder, chosen model or scene entity, search, the
  scroll of the list and of the folder tree), saved by `PANEL:SaveTab` when the player leaves a tab and given back by
  `PANEL:SetMode`; a folder or model gone meanwhile falls back to All models or no choice (`PANEL:FolderExists`).
- **Users**: a virtual folder (`'\2users'`) beside Workshop's, holding Unfiled and the player's folders; it lists every
  model not from a Workshop package; New folder from it or from a virtual folder makes a folder at the top level.
- Texts: `mmdhl.ui.folder.users` (new) and `mmdhl.ui.character.height` (with `{meters}`) in the seven languages.
- Offline: `tools/tests/hotloader_library_rows_harness.lua`, scenarios `users_tree`, `tab_memory`, `height_metres`.
- In the copy of the public build (`out/qol/evidence/pubK`): the library's roots All models | Users | Workshop, Users
  holding Unfiled and listing 18 models; a chosen character's line "99% of original size · height ≈ 68 units (1.68 m)";
  after Physics & Performance and back the same folder (Users), the same character (Acheron) chosen; Static Props'
  roots All props | Users | Workshop.

## Item 4: the MMD flashlight in the RTX Remix tab

`MMDVMDNPC.BuildLightingControls(panel)` (`mmd_vmd_npc/cl_flashlight.lua`) builds the RTX Lighting controls; the
tool's sub-tab calls it, and a `PopulateToolMenu` hook adds **RTX Remix > Lights > MMD flashlight**
(`mmd_vmd_npc_lighting`) with the same builder in RTX starts. All controls are bound to the
`mmd_vmd_npc_flashlight_*` convars; the toggle key's binder now follows its convar too (`DBinder:SetConVar`), so a key
set on one page shows on the other. The page's name in the player's nine languages (`mmd_vmd_npc.lighting.page`).
Offline: `tools/tests/test_mmd_lighting_page.py`. In the copy: the page under RTX Remix > Lights, and with
`mmd_vmd_npc_flashlight_rim` set to 1.5 both it and the sub-tab's builder show Rim light 1.50 (pubK shot 04).

## Item 5: a day of up to 24 hours

The Sky and weather page's Day length slider runs 2-1440 minutes (it stopped at 240; a DNumSlider clamps its convar
to its range when it shows). The clock (`math.max(minutes, 0.1)`, `dt / (minutes * 60) * 24`) needed no change. In
the copy the slider stood at its end at 1440 (pubK shot 05).

## Item 10: the PBR note

The note existed (ADRs 0217, 0219). In the user's game its cookie `nativeloader.pbr-note` was `dismissed` (the field
install's `garrysmod/mn.db`, read only): they had closed it for good. The note now says "More RTX Remix PBR resources"
/ "More Remix PBR resources are in SheepyLord's RTX Remix collection on the Steam Workshop.", opens the user's address,
and keeps its state under a new cookie, `nativeloader.pbr-resources`, so it shows once more to everyone. Offline:
`tools/tests/test_pbr_note.py` (an `old-dismissed` scenario). In the copy of the public build the note showed at the main
menu with its three buttons (`out/qol/evidence/pubD/menu.png`).

## Item 3: Edit Bones

Garry's Mod's Edit Bones says "Failed to initialize bone manipulation widget." only when the engine refuses one of the
`widget_bone` entities `widget_bones:Setup` makes, one for each bone with a parent that the model draws at its first
level of detail (`lua/autorun/properties/bone_manipulate.lua:45-50`, `lua/entities/widget_bones.lua`, `Setup`).

- **Not reproduced in the user's flow.** In the PoC (x86-64) and a copy of the public build 27128702 (the user's
  branch), Edit Bones started on a vanilla ragdoll (37 widgets) and on an imported character (54), with the Dynamic
  Ragdoll Collision Joint and the Dynamic Active Ragdoll off and on; spawning and removing four characters in each mode
  left 293 entities (147 networked) as before; removing a ragdoll with Edit Bones on it removed its widgets.
- **No add-on of the user's changes it**: the 808 `.gma` files of the user's Workshop folder and the loose add-ons were
  read for replacements of `ents.Create`, `scripted_ents.Register`/`Get`, the widget files, Edit Bones and for
  `PreRegisterSENT` hooks (one, Draconic Base's, only for `drc_npc_` classes).
- **The cause, shown in the copy**: the engine refuses an entity once 8,185 networked entities are in use in a
  single-player game (`server.dll`, read in its disassembly: 8,186 less a value of the globals). Filled with
  `prop_dynamic` entities up to the refusal, then given 20 back, Edit Bones on a ragdoll printed the engine's "Not
  creating entity 'widget_bone' - too many edicts! (8185 current, 8185 allocated, 8192 max)" and then the user's
  line; with the props removed it started (37 widgets). In the user's scene the game must have held over 8,100
  networked entities (8,185 less the 40-60 widgets a character needs): one more prop still spawns, the widgets do not.
  What held them cannot be read afterwards.
- **The fix**: `companion/nativeloader/lua/autorun/server/nativeloader_edit_bones.lua` adds a second chat line after
  Edit Bones' own with the count before it began, what Edit Bones needs and the three classes with the most
  networked entities; in the copy: "Edit Bones could not start: the game has 8185 of its 8192 networked entities in
  use and this needed 38 more. The most: prop_dynamic 8022, info_player_start 33, env_soundscape 19." (the wording
  and the count before Setup were tightened after that run). Offline: `tools/tests/test_edit_bones.py` (10
  scenarios). The next time it happens the line names what to remove or which add-on leaks entities.

## Item 8: ARC9's attachment icons

ADR 0240 (the load accelerator) gives ARC9 a stand-in material per attachment icon while a map loads and decodes the
icon at its first draw, putting its texture into the stand-in. Under RTX that texture never reached the picture:
reproduced in the PoC and in the copy of the public build, 267 stand-ins, the customization menu's icons white and
grey squares; a probe drew one icon three ways side by side (the decoded stand-in white, GMod's own
`Material(path, "mips smooth")` and a fresh `CreateMaterial` with the texture the icon); `SetTexture` again with
`Recompute()` and `rtx_texture_bind_cache 0` changed nothing. ADR 0384: once decoded, GMod's own material for the
icon is drawn and read in the stand-in's place (`fs_accel/addon/lua/nlloadaccel/arc9_icons.lua`, `resolve`). In the
copy with the fix: `NLLOADACCEL_ICONS` 267 stand-ins, 8 decoded when the MP5's menu opened, the icons drawn
(`out/qol/evidence/pubB/shot-06-mp5-customize.png`). Offline: `tools/tests/test_arc9_icons.py` (the harness now checks
that the stand-in is not what is drawn, also for one whose `SetTexture` does nothing).

## Items 7 and 9: the ARC9 view model under RTX

The user's MP5 (their screenshot: the suppressor in front of the front sight with its rear end and bore toward the
eye, oversized chrome rail clamps over the receiver) and the AUG's black lens with a small green dot are two faces of
one thing: something ended path tracing before or inside the view model pass. The RTX runtime path traces a frame up
to its first 2D draw into the screen or read of the screen and rasterizes everything after it (RESEARCH, R25).

- **Reproduced in a copy of the public build 27128702** (the user's branch) with ARC9 and Gunsmith Reloaded, the
  user's loadout, the Desert Tan camo and the clock charm, a probe reading the screen at a chosen point
  (`out/qol/evidence/pubC`, `pubG`, `pubH`):
  - in `PreDrawViewModels`: the AUG's lens black with the green dot and the scope body flat, the MP5 unlit with
    bright chrome clamps (pubC 04, 07, 08); without the read the lens shows the magnified, path-traced view (pubB 09);
  - at the start of ARC9's `ViewModelDrawn`, after the gun's own model and before its attachments: the user's MP5
    exactly (pubG 02): the body path traced with the runtime's view-model handling, the attachments rasterized
    afterwards where the game projects them, with nothing between them in depth.
- **Not reproduced as the user saw it.** With ARC9 alone and with all 858 of the user's Workshop subscriptions mounted
  (pubD), no screen read or 2D draw into the screen came before the view models (thousands of frames: empty hands,
  the MP5, the AUG aimed), and the gun and scope were path traced. The user's game also has loose add-ons, a scene and
  settings this copy did not; which of them did it is not known.
- **The fix (ADR 0385)**, `companion/nativeloader/lua/autorun/client/nativeloader_view_model_pass.lua`: in RTX starts,
  from the frame's start until its view models are drawn, a read of the screen is made after them, and 2D drawn into
  the screen (or a target of its size) while they are drawn is left out; each call site is named once on the console
  (`nativeloader_view_model_pass_status`), `nativeloader_guard_view_models 0` turns it off. The render guard decides
  first (`NativeLoaderRenderGuard.WouldRefuse`), and calls it refuses reach it by a tail call with the add-on still
  its caller; its window opens and closes first in the guard's dispatcher (`BeforeEvent`), so an add-on's own
  `PreDrawEffects` callback (the ARC9 patch ends path tracing there on purpose) is never taken for one inside the view
  models. In the copy with the fix (pubH, pubJ, pubM, pubN): the forced read before the view models and the one inside the
  pass leave the MP5 and the AUG's lens path traced, a forced 2D square inside the pass is not drawn, and with
  `nativeloader_guard_view_models 0` in the same session the read inside the pass gives the user's picture again.
  The first build compared a target's size with `ScrW()`, which answers the bound target's own size inside it, so
  the clock charm's text into its 256 x 256 screen was taken for screen 2D and left out (its screen went black,
  pubH): the screen's size is now read at `PreRender` and the harness's `ScrW` answers as the game's does.
- **The first-use lag** (the user: half a minute at the first magnified scope): seen in 2 of 6 sessions that measured it, 4-5 s in the
  PoC (x86-64) and about 13 s in the copy (pubC: five frames after the first aim, then none for the rest of a 10 s
  window; the runtime log's 15 s texture-manager ticks 28 s apart), each at the first AUG aim early in a session; not
  in the other four (pubB, pubD, pubE, pubF), two of them also a first aim early in a session with the CPU sampler
  armed on the aim (pubE, pubF). The ARC9 patch's first-use work measured free: its render target (`GetRenderTargetEx`, 0.000 s) and its
  hash through `RemixConfig` (0.000 s) made before the aim left no frame over 30 ms. Another session's game shared
  the GPU during the copy's runs. The cause is not found; nothing was changed for it. A sample of the stall in the
  user's game (the lag report, or the CPU sampler on the game's process when it happens) would show where it waits.

## Where it was tested, and what was not

- **The Release gate** (`tools\test.ps1 -Config Release`) passes on the branch with everything above: the
  conventions, the 64 C++ tests and 2,794 Python tests in `tools` (among them this round's `test_edit_bones.py`,
  `test_view_model_pass.py`, `test_mmd_lighting_page.py` and the updated library rows, ARC9 icons, sky, PBR note and
  lights tests). The last in-game checks (pubN, pubO) ran the package built from the same files.
- **The PoC** was held by another session (the gm_concretecity remaster's, `out/r10/poc.lock`, a hold of up to eight
  hours from 11:08 UTC) after the first two runs here (diag1, diag2: Edit Bones and the MP5 on the x86-64 PoC). A
  message to that session expired undelivered. The remaining runs (pubA-pubO) went to a copy of the user's public
  build outside the repository (`<public-build copy>`, made with `make_vanilla_copy.py`, the loader installed with
  `poc_session.py install`, the PoC's Model Hotloader library copied in), without the lock and beside that
  session's running game: the GPU was shared, so timings (the scope lag above) are not clean.
- One `--workshop` start of the copy (pubD) made Steam fetch the account's pending subscription updates into the
  shared Workshop folder ("Addon 1 of 84").
- **Not tested in the field game**: nothing here needed it once the copy of the same build reproduced items 3, 7, 8
  and 9; the field install was only read (its add-on list, `cfg/client.vdf` settings, the menu cookie, Remix configs).
- **Not found**: what ended path tracing inside the view model pass in the user's session (ADR 0385 now prevents
  it and names the call site on the console), and the cause of the first-scope lag.
- **Edit Bones' line** in its final wording, in the copy (pubL): "Edit Bones could not start: the game has 8166 of its
  8192 networked entities in use and Edit Bones needs 38 more for this one. The most: prop_dynamic 8022,
  info_player_start 33, env_soundscape 19."

## Seen while testing, not changed

- **A second clock while aiming.** With ARC9's Basic Clock charm, the companion's 2D redraw of gun screens
  (`nativeloader_toolgun.lua`, R24) draws the screen where its projection with the view model's field of view puts it;
  while aiming that is not where ARC9 draws the gun, and the 3D screen shows the time too (pubJ, pubM and pubN shot
  05). Not from this round: the same with nothing forced and with `nativeloader_guard_view_models 0` (pubO 01, 02).
- **A black red dot sight with ARC9's Desert Tan camo.** Aimed, the Barska's body is black while the camo is on, with
  nothing forced, with the view-model pass on and off, and with the clock taken off (pubO 01-03; no call site named on
  the console); with the camo taken off too, the sight is shaded and its markings show (pubO 04). Not from this round;
  how ARC9's flat camos reach the renderer is a follow-up.
