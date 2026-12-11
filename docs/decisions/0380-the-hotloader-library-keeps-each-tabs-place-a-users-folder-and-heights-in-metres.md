# 0380. The Model Hotloader's library keeps each tab's place, a Users folder, heights in metres

- Status: Accepted 2026-12-10, the user's QoL requests of the same day (items 1, 2 and 6 of the round). Package only
  (`packages/model-hotloader`, `mmdhl/ui.lua` and the library's texts in its seven languages).
- Changes [ADR 0377](0377-workshop-models-listed-before-the-scans-checks.md)'s folder tree (where the player's own
  folders sit), not how it is listed.

## Context

The user, on screenshots of the spawn menu's External Models tab:

1. "Also show model size in meters in the hotloader menu." Below a character's Model size slider the panel said
   "103% of original size · height ≈ 64 units".
2. "In hotloader menu, when switching between top bars, the current selection and folder view got reset, please make
   it remember." `SetMode` cleared the chosen model, the search and, for a Workshop package or Deleted Workshop
   folder, the folder: back on Character Models after Physics & Performance the panel said "Select a model".
3. "In hotloader folder section, make all user's folder into a big category of 'Users', like the workshop has the
   workshop tab." The player's own folders sat at the tree's top level beside the Workshop node.

The importer's size for PMX: SCMI's 0.08 m per PMX unit at 40.457 Source units per metre, 3.23656 Source units per
PMX unit (`packages/model-hotloader/source/mmdhl/native/runtime.hpp`, `ScmiSourceUnitsPerPmx`; `props/pmx.cpp` beside it). The static-prop importers use
other scales: glTF, GLB and Blender 39.37 units per metre (an inch a unit), FBX its own unit scale times 0.3937, OBJ
1 or, for a model under 8 units across, 39.37 (`props/import.cpp`, `props/blend.cpp`).

## Decision

1. **A character's height in metres beside its units**, with the importer's own scale: metres are units / 40.457
   ("height ≈ 64 units (1.58 m)"). The static props' dimensions stay in units: their scale depends on the file format
   (and on a guess for OBJ), so one conversion would be wrong for most of them.
2. **Each top tab keeps its place while the session lasts.** Leaving Character Models, Static Props or In this map
   remembers its folder, its chosen model (In this map: the entity), its search and the scroll of its list and folder
   tree; coming back restores them, and the chosen model's details and preview show again. The memory is the file's,
   not the panel's, so a panel built again (a language change) finds it; nothing is written to disk. A folder that is
   gone meanwhile (removed, its package unsubscribed) falls back to All models, a model that is gone to no choice, an
   entity that is gone to none. Physics & Performance keeps its sub-tab as before.
3. **A Users node in the folder tree, like the Workshop's.** All models, then **Users** (expanded) with Unfiled and the
   player's own folders and subfolders, then Workshop with its packages, then Deleted Workshop. Clicking Users lists
   every model not from a Workshop package (Unfiled and every folder), as Workshop lists every Workshop model. Its
   right-click menu has New folder (a folder at the top level of the player's own); New folder while Users, Workshop or
   Deleted is chosen also makes it at the top level, never inside a virtual folder (before, a folder could be asked
   for "inside" the Workshop node). Both the Character Models and the Static Props trees.

## Consequences

- One new text (`mmdhl.ui.folder.users`) and a changed one (`mmdhl.ui.character.height`, with `{meters}`) in the
  seven languages, translated by Claude (not reviewed by a person). Decimals use a dot in every language.
- The spawn-menu panel and the library window share one memory (they are the same panel class).
- Tests: `tools/tests/hotloader_library_rows_harness.lua`'s scenarios `users_tree`, `tab_memory` and
  `height_metres` (the real `ui.lua` in a mocked GMod), and a run in a copy of the public build (Users and its rows,
  1.68 m, the same folder and character after another tab and back)
  ([qol-2026-12-10-report.md](../handover/qol-2026-12-10-report.md)).
