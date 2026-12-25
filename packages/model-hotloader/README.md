# packages/model-hotloader

The Model Hotloader's part of the RTX package: the importer that turns PMX, PMD, VRM, FBX, glTF and DAE characters
and OBJ, FBX, glTF, PMX and Blender static props into ragdolls, NPCs, player models and placeable props at run time.
Its origin is [SheepyLord/Gmod-Model-Hotloader-with-Vulkan](https://github.com/SheepyLord/Gmod-Model-Hotloader-with-Vulkan)
(MIT, `LICENSE`; the natives' libraries' licences in `licenses/`), release 2.3.1, with this repository's own changes.

| Path | What |
|---|---|
| `mmd_hotloader/` | The add-on, deployed as `garrysmod/addons/mmd_hotloader` |
| `overrides/installation.lua` | Replaces the add-on's install check (`tools/workshop.json` `--addon-file`): game-build findings only in diagnostics ([ADR 0125](../../docs/decisions/0125-hotloader-game-build-findings-are-diagnostics.md)) |
| `bin/` | The natives, deployed to `garrysmod/lua/bin`: `gmcl_`/`gmsv_mmdhl_win64.dll`, `mmdhl_runtime_win64.dll`, the import worker `mmdhl_worker.exe`, CoACD's `lib_coacd.dll` (its wheel's DLL), and `mmdhl-native-release.json` |
| `mods/mmdhl_pbr_linlong/` | RTX Remix PBR materials for Linlong, the character the add-on comes with (`mmd_hotloader/data_static/mmdhl`), deployed to `rtx-remix/mods/mmdhl_pbr_linlong` (`--mod`): the user's pack of 2026-11-16, made with rpai ([ADR 0231](../../docs/decisions/0231-linlongs-rtx-pbr-ships-with-the-model-hotloader.md)); its hair texture evened and its maps made stronger the same day ([ADR 0236](../../docs/decisions/0236-linlongs-pbr-an-evened-hair-texture-and-stronger-maps.md)) |
| `source/` | The natives' source ([Source.md](source/Source.md)): the origin's commit with its author's staged changes, and this repository's changes as patches |

## The natives

The four natives are built from `source/mmdhl` by [`tools/ci/build_hotloader.ps1`](../../tools/ci/build_hotloader.ps1.md),
which also regenerates the add-on's hash records for them, `mmd_hotloader/lua/mmdhl/native_policy.lua` (the add-on
loads only natives whose SHA-256 it lists) and `bin/mmdhl-native-release.json`
([ADR 0107](../../docs/decisions/0107-the-model-hotloaders-natives-built-from-a-source-copy.md)). GitHub's package
workflow builds them for a release; during development they are built here and imported with `tools\inputs.py import`
with the two records ([ADR 0108](../../docs/decisions/0108-releases-built-on-github-by-hand-development-built-here.md)).
`tools/ci/pins.json` `hotloader` names the origin, its base commit, the release and the source copy.

```powershell
python tools\inputs.py extract model-hotloader --prefix source/mmdhl/ --dest out\<task>\stage\mmdhl   # then edit there
tools\ci\build_hotloader.ps1 -Source <abs>\out\<task>\stage\mmdhl -Vendor <the add-on's bootstrapped vendor folder> -Work <abs short folder> -Out <abs>\out\<task>\built
python tools\inputs.py import model-hotloader --file <built>\model-hotloader\bin\mmdhl_worker.exe=bin/mmdhl_worker.exe ...
```

Extract the stage (a copy of this folder holds `native/shape_atlas.hpp` as `.xz`), give the script absolute paths,
and import the changed sources, a patch of them and `Source.md` with the four natives and both records.

## This repository's changes

- **R19** (the pre-release review): models read their files only inside their own folders, file-access grants keyed on
  the script that asked, a memory budget for loads, loads stopped when the module closes, remote collision shapes
  dropped when unused (`source/r19-changes.patch`).
- **R21-B**: game-build findings only in the installation's diagnostics (`overrides/installation.lua`).
- **2026-11-10, the user's import report** ([handover](../../docs/handover/hotloader-import-report.md),
  [ADR 0152](../../docs/decisions/0152-hotloader-imports-fast-by-default-and-props-drawn-without-render-meshes.md)):
  - static props draw their meshes themselves (`mmd_hotloader/lua/mmdhl/props/render.lua`): their `GetRenderMesh`
    proxy entities crashed the material system's render thread in queued rendering, and the importer previews every
    new import at once;
  - detailed collision (CoACD) serves one import and is no longer a remembered default; a remembered one went back to
    the single hull once (`props/library.lua`, `library.lua`, `ui.lua`, the seven catalogs);
  - the import shows a percentage through every slow stage: CoACD's passes read from its log and its merge estimated,
    a character's Source materials and their package (`source/import-progress.patch`).
- **2026-11-15, the Animation Player's ragdoll collision**
  ([ADR 0224](../../docs/decisions/0224-the-animation-player-answers-a-click-with-its-built-flags.md)): the hair and
  clothing physics' scene capture puts the bodies of an entity flagged `MMDHLSceneExcluded` in its excluded list
  (`mmd_hotloader/lua/mmdhl/secondary_collision.lua`). The character motion importer's colliders, which follow a
  dancing NPC's ragdoll bodies, carry the flag, so hair and clothing collide as before.
- **2026-11-16, the user's report of a black patch on a skirt under RTX**
  ([handover](../../docs/handover/backface-twins-report.md),
  [ADR 0228](../../docs/decisions/0228-back-face-copies-deform-with-the-layer-facing-outside.md)): a character's back-face
  copies (`X+` layers: another part's triangles with the opposite winding) take, at load, the skinning and the vertex
  morph offsets of their twins on the layer facing outside, so a copy can no longer stand outside its cloth and shade
  it black (`source/backface-twins.patch`: `native/backface_twins.hpp`, `model.cpp`, `runtime.hpp`, the C++ test).
- **2026-11-16, Linlong's RTX PBR** ([report](../../docs/handover/linlong-pbr-report.md),
  [ADR 0231](../../docs/decisions/0231-linlongs-rtx-pbr-ships-with-the-model-hotloader.md)): the Remix mod of the user's
  `linlong-rtx` pack (normal, roughness and emissive maps at 2048 for her outfit, hair and flowers), unchanged, as
  `mods/mmdhl_pbr_linlong`. Her PMX's terms forbid redistribution; the user chose to ship it in the public package
  anyway, as the model itself has been. The pack's copy of her model files is the add-on's own and is not stored again.
- **2026-11-16, Linlong's PBR retuned** ([report](../../docs/handover/linlong-pbr-tune-report.md),
  [ADR 0236](../../docs/decisions/0236-linlongs-pbr-an-evened-hair-texture-and-stronger-maps.md)): `mods/mmdhl_pbr_linlong` made again with rpai from her
  per-model preset (`skills/mmd-remix-pbr/tool/presets/models/linlong_801f3bcf.json`): evened copies of her
  two hair sheets as their albedo, the outfit's game normal maps at 3.0, hair at 2.4 with anisotropy along the
  strands, glossier materials; 28 DDS at 2048 (117 MB).
- **2026-11-16, the mesh separator** ([report](../../docs/handover/mesh-separator-report.md),
  [ADR 0232](../../docs/decisions/0232-the-mesh-separator.md)): the Mesh Separator tool
  (`mmd_hotloader/lua/weapons/gmod_tool/stools/mmdhl_separator.lua`) and `mmd_hotloader/lua/mmdhl/separator/` (the
  selection engine `mesh.lua`, the client, the editor, the server's checks and placement, what both realms share); a
  piece's `source_material` in the prop renderer (`props/render.lua`); its origin and a character's terms in the props
  library (`props/library.lua`); one convex around all of a prop's hulls when the physics engine refuses them
  (`props/server.lua`); the new worker call in the install check's guard (`mmdhl/installation.lua`,
  `overrides/installation.lua`); 63 texts in the seven catalogs; the natives' `mesh` job and the bindings
  `SeparatorMesh` and `PropFromMesh` (`source/separator.patch`).
- **2026-11-16, the separator's selection in its editor only**
  ([ADR 0233](../../docs/decisions/0233-the-mesh-separator-selects-in-its-editor.md)): a left click opens the editor and nothing is drawn on the model in the
  world (`mmd_hotloader/lua/mmdhl/separator/client.lua`, the tool, `separator/editor.lua`); seven texts fewer in the
  seven catalogs.
- **2026-11-16, the repository review's fixes** (its findings 6, 9, 11, 18, 25, 26, 27 and 28 on these natives;
  `source/review-fixes.patch`, see [Source.md](source/Source.md)): cache textures decoded as PNGs only; manifests
  checked before their material lists are read; back-face copies welded in linear time; empty remote collision shapes
  refused and remote speeds capped; shadow entity indices bounded; a Zstandard description of too many weights
  refused. Reload's source paths leave `garrysmod/data` for `%LOCALAPPDATA%\ModelHotloader\sources`, and another
  server's scripts get no absolute path: the library reads the paths from the natives (`mmd_hotloader/lua/mmdhl/library.lua`
  `SourcePaths`, `props/library.lua`; `ui.lua` offers the bone window's re-import only with a path), and a damaged
  list is named where it is kept (`library.lua`, `library.import.registry_damaged` in the seven catalogs). The file
  access manager lists each remembered folder by its own name and dates (`mmd_hotloader/lua/mmdhl/file_access.lua`):
  the natives' list no longer hands out the label, script and folder a remembered folder is matched by.
- **2026-11-16, the map-start work done once, the warm characters after the map runs** (the second load speed-up plan,
  items H1-H3; [report](../../docs/handover/load-speedup-2-report.md),
  [ADR 0238](../../docs/decisions/0238-the-hotloaders-map-start-work-once-and-after-the-map-runs.md)): a burst of
  `mmdhl_catalog` messages builds the library once on the next tick (`library.RequestRefresh`), and a single-player
  client does not build it for the catalog at all (`mmd_hotloader/lua/mmdhl/sharing.lua`); a rebuild decodes each
  manifest once while its size and time stay the same (`mmd_hotloader/lua/mmdhl/library.lua`; since ADR 0514 it keeps a
  brief of it, not the manifest);
  the map start's `PruneRigs` and restoration share one table of decoded rigs (`sharing.lua`, `readRig`); in a game a
  player hosts, the characters the memory profile keeps ready are made ready once the map runs, one character every
  3 s from 5 s after the host's catalog request, 90 s at the latest (`mmd_hotloader/lua/mmdhl/actors.lua`,
  `mmdhl.readiness.HostReady`/`WarmNext`; the catalog command starts it, `sharing.lua`).
- **2026-11-17, hair and clothing leave out what nobody sees**
  ([ADR 0245](../../docs/decisions/0245-mmd-hair-and-clothing-leave-out-what-nobody-sees.md)): the scene capture of the
  hair and clothing physics (`mmd_hotloader/lua/mmdhl/secondary_collision.lua`) puts the bodies of entities nobody can
  see in its excluded list, each tick while they stay hidden: no-draw, render mode none, colour alpha 0 under a render
  mode that applies it, an engine entity without a model, a model scaled below 1 %, or a model whose selected
  bodygroups hold no mesh (read once per model from its MDL header). Enhanced Death Animations' death-animation
  helpers, `prop_dynamic` entities whose model's only bodygroup is blank, were the reported case. A bone follower is
  as visible as its model, a character as this add-on draws it; an entity with `MMDHLSceneStandIn` (the VR hands'
  spheres) still collides. `mmdhl.SceneHidden(ent)` and `mmdhl.sceneDiagnostics.hiddenEntities` tell what is left out.
- **2026-11-21, Workshop models installed several at once** (the user's report of a pack that lagged at each model and
  installed slowly; [report](../../docs/handover/pack-install-report.md),
  [ADR 0255](../../docs/decisions/0255-workshop-models-install-several-at-once.md)): `mmd_hotloader/lua/mmdhl/workshop.lua`
  keeps a few models in hand, streams one file at a time within the same 4 ms of each frame, lets up to three commits and
  up to four asset checks (one per six logical threads) run at once, moves a file two models share once, and tries a
  check that failed beside others again alone; installed models reach the library through `library.Add`
  (`mmd_hotloader/lua/mmdhl/library.lua`: the entry a rebuild makes, from the new models' files alone), at most every four
  seconds, instead of a full rebuild per model, each manifest decoded as its model installs (`library.Prime`); the state
  file is written once for a burst. The natives run a file's
  commit and a model's asset check below normal CPU priority (`source/install-priority.patch`).
- **2026-11-21, the library window adds rows for new characters** (the follow-up ADR 0255 left: each library update of
  a pack's install rebuilt the open window's whole list; [report](../../docs/handover/library-rows-report.md),
  [ADR 0258](../../docs/decisions/0258-the-library-window-adds-rows-for-new-characters.md)): `library.Add` records the
  ids each revision listed (`library.added`, the last sixteen; `library.Relist` clears it), and the library window
  (`mmd_hotloader/lua/mmdhl/ui.lua`) brings their rows up to date alone (`AddRows`): new rows for new characters, the
  rows of characters listed again (a package's model over the player's own copy) dressed again, with the code a rebuild
  uses (`AddRow`, `DressRow`) and each where a rebuild's sort puts it, the folder tree, total, counts and details
  brought up to date and the selection left as it is; a row that would have to go and any other change still build the
  list again (`Refresh`). The folder tree relabels a package's node when only its count of models changed, instead of
  being built again (`RefreshFolders`).
- **2026-11-25, a ragdoll's MMD physics starting far from the model** (the user's report;
  [handover](../../docs/handover/boneless-bodies-report.md),
  [ADR 0266](../../docs/decisions/0266-a-body-without-a-bone-starts-with-the-character.md)): a PMX rigid body without a
  bone (skirt lattices, chest helpers) rides with the bone of the nearest boned body through its joints, else the
  Source root, wherever the natives place a body from the animation; before, every spawn, Reset physics and teleport
  put it at the map's origin and its joints dragged the chains it links across the map
  (`source/boneless-bodies.patch`: `native/secondary.hpp`, `secondary.cpp`, `secondary_quality.cpp`, the C++ test and
  its fixture).
- **2026-11-27, the frames cost nothing without a character** (Codex's finding, relayed by the user: the pre-render
  callback used 0.46 ms a frame with no imported character; [report](../../docs/handover/hotloader-idle-report.md),
  [ADR 0273](../../docs/decisions/0273-the-hotloaders-frames-cost-nothing-without-a-character.md)): the client's entity
  list (`mmd_hotloader/lua/mmdhl/carrier.lua`) checks the entities known to carry a model at every list and any other
  candidate only when something may have given it one (its creation, its return into view, `EntityNetworkedVarChanged`
  for `MMDHLAsset`, `mmdhl.NoteCarrier`), with the others in turn as a safety net, instead of every prop, ragdoll and
  NPC at every list; legacy `mmdhl_ragdoll` entities are searched for only while one exists (`mmdhl.HasLegacyRagdolls`,
  `client.lua`); the render boundary leaves out the presentation and the natives' frame step and cache sweep two
  seconds after nothing needs them (`native_render.lua` `mmdhl.NativeIdle`, `instances.lua` `mmdhl.HasClientInstances`);
  the server's `MMDHL.NativePose` tick searches for ragdolls with a server-side world only once one exists.
- Performance round 2, H1. Indexed carriers can read the current engine bone palette in one native
  capture per presentation. Client-only copies keep their own bone methods. The Lua physics LOD and
  water readers retain the full scaled matrices. `mmdhl_native_bone_capture 0` restores the previous
  capture and visibility paths. [H1 report](../../docs/handover/perf-r2-hotloader-report.md)
- **2026-12-01, realistic ragdoll joints, experimental and off by default** (the user's request;
  [report](../../docs/handover/realistic-ragdoll-report.md),
  [ADR 0295](../../docs/decisions/0295-realistic-ragdoll-joints.md)): `mmd_hotloader/lua/mmdhl/anatomy_model.lua` (the
  data, from the literature, and the math, free of the game's API) and `anatomy.lua` (the game: the server's
  `mmdhl_realistic_ragdoll` switch, passive joint moments on Model Hotloader ragdolls each tick as internal angular
  impulses, relaxed fingers on the client by bone manipulation); the autorun includes them after
  `physics_editor.lua`, the ragdoll editor's Feel tab shows the switch (`physics_editor_ui.lua`), three texts in the
  seven catalogs. While the switch is 0 nothing runs. No native change.
- **2026-12-03, no saved character made ready ahead in a game a player hosts** (the user's report of severe stutter
  in a map's first minute, and their choice "When first used"; [report](../../docs/handover/first-minute-stutter-report.md),
  [ADR 0326](../../docs/decisions/0326-a-game-a-player-hosts-makes-no-saved-character-ready-ahead.md)): in
  single-player and on a listen server `mmdhl.RestoreActors` publishes every saved entry from metadata and makes none
  ready, so each loads at its first use; the queue of 2026-11-16 that made the kept characters ready one every 3 s once
  the map ran (`mmdhl.readiness.HostReady`/`WarmNext`, started by the host's catalog request in `sharing.lua`) is gone:
  each of those froze the game for 0.15-0.8 s through the map's first half-minute in the user's game
  (`mmd_hotloader/lua/mmdhl/actors.lua`, `R.Hosted`; `sharing.lua`). A dedicated server makes the chosen characters
  ready at the map's start as before, and only there do the `mmdhl_warm_characters`/`mmdhl_warm_mib` overrides apply.
- **2026-12-03, the Workshop scan takes a share of each frame** (the same report;
  [ADR 0328](../../docs/decisions/0328-scans-after-a-maps-start-take-a-share-of-each-frame.md)):
  `mmd_hotloader/lua/mmdhl/workshop.lua`'s scan gives its coroutine a pacer (`ScanBudget`, 4 ms, exported as
  `mmdhl.workshop.ScanBudget`); `discover`, both realms' `W.Reconcile(fresh,pace)` and the size and time looks of
  `complete` and `verify` yield through it, and `W.Reconcile` walks a list of the keys. In the user's game the
  reconciliation's 2,000-odd looks were one frame of 0.24-10.7 s a second after the map's start.
- **2026-12-04, GMall 2's load crash** ([report](../../docs/handover/gmall-pureclass-report.md),
  [ADR 0337](../../docs/decisions/0337-skip-vphysics-pure-virtual-collisions-in-scene-capture.md)):
  the native scene capture checks a collision shape's mesh-reader method before asking VPhysics
  to enumerate it. The field dump reached a pure virtual method there; such a shape is skipped
  instead of ending the game (`source/scene-collision-guard.patch`), and `mmdhl/secondary_collision.lua`
  names its entity on the console once a map.
- **2026-12-07, bone scale and a character's own bones** (GitHub issue 29;
  [report](../../docs/handover/issue29-bone-tools-report.md),
  [ADR 0376](../../docs/decisions/0376-bone-scale-and-a-characters-own-bones-for-posing-tools.md)): a carrier bone's
  `ManipulateBoneScale` (Edit Bones' and Ragdoll Mover's scale modes) scales the part of the character it carries
  and every bone below it, and a scale of 0 hides it instead of stopping the frame's later characters (`source/bone-tools.patch`); **Pose
  bones…** in the context menu (`mmd_hotloader/lua/mmdhl/bone_pose.lua`) poses the PMX bones the carrier does not
  drive, the bones below a posed bone following it (hair and clothing held out of the physics).
- **2026-12-21, Proton** (GitHub issues 33 and 48; [report](../../docs/handover/proton-hotloader-report.md),
  [ADR 0379](../../docs/decisions/0379-garrys-mod-under-proton.md)): Wine and Proton have no Compression API, so the
  game ended at every map's start (`unimplemented function Cabinet.dll.40`). Under Wine the natives now read packed
  models with the portable XPRESS Huffman decoder and store new blocks raw. On Windows every block still goes through
  Windows' API (`source/proton-compression.patch`; the test `windows_packed_models` checks both).
- **2026-12-21, nothing held while Lua may run** (the security review of that day;
  [report](../../docs/handover/security-fixes-report.md),
  [ADR 0454](../../docs/decisions/0454-nothing-of-a-modules-state-held-while-lua-runs.md)): poses are read without
  metamethods, nothing is pushed while a lock is held, and a character, a map's characters or a preview that Lua takes
  away while they are drawn (a material's proxies are Lua) are freed when the draw ends (`source/lua-safety.patch`; the
  test `draw_scope`).
- **2026-12-21, bullet holes in imported characters' clothing, phase 2 of GitHub issue 41** (off and not announced
  until the user has tried it; [report](../../docs/handover/issue41-phase2-report.md),
  [ADR 0444](../../docs/decisions/0444-bullet-holes-painted-by-the-hotloaders-natives.md)): the natives find where a
  shot meets a character's drawn mesh, paint the hole into a damage mask per part and draw that part's damaged
  triangles with it through RTX Remix's `rtxmask_*` exports (runtime patch 0152), the material and its PBR unchanged
  (`source/bullet-damage.patch`); test commands behind `mmdhl_damage_test` in `mmd_hotloader/lua/mmdhl/damage.lua`.
- **2026-12-21, bullet holes from the game's hits, phase 3** (off and not announced;
  [report](../../docs/handover/issue41-phase3-report.md),
  [ADR 0448](../../docs/decisions/0448-bullet-holes-from-the-games-hits.md)): the server sends the game's bullets,
  buckshot and explosions on carriers to the players who see them, each client paints them on its own pose
  (`mmd_hotloader/lua/mmdhl/damage.lua`, both realms); a Bullet holes sub-tab of Physics & Performance and its texts in
  the seven catalogs (`damage_ui.lua`, `ui.lua`); a right-click clear and a choice of parts per character; the natives'
  rebuild, retired masks and chunk index built ahead (the same patch).
- **2026-12-21, bullet holes for players who see a character later, corpses, duplicates and saves, phase 4** (off and
  not announced; [report](../../docs/handover/issue41-phase4-report.md),
  [ADR 0450](../../docs/decisions/0450-bullet-holes-for-later-players-corpses-and-copies.md)): the server keeps each
  character's last 64 hits, a game asks for them when it gets a new instance for the character and paints the ones it
  lacks a few a frame, corpses and players' ragdolls take them, copies and saves keep them as the entity modifier
  `MMDHLDamage`, and Show holes on this computer off clears every character (`mmd_hotloader/lua/mmdhl/damage.lua`).
  Such a hit is traced in the pose it was made in, which the log keeps, by the word of the game that painted it first,
  and the hole limit puts kept holes back from the texels each shot remembers
  ([ADR 0451](../../docs/decisions/0451-a-hit-painted-later-is-traced-in-the-pose-it-was-made-in.md)); a crash after a
  clear and a shot and the findings of a code review fixed (the natives rebuilt, `source/bullet-damage.patch`).
  What a review found before the merge
  ([ADR 0453](../../docs/decisions/0453-bullet-holes-before-anyone-turns-them-on.md)): no setting is saved until somebody
  changes it, nothing runs while the switch is off, an older hit is found again by its word alone, no bullet stops the game
  on parts that repeat their texture, and fingernails and faces stay whole whatever their names carry (`damage.lua`,
  `damage_ui.lua`, `i18n.lua`, the catalogs, the natives).
- **2026-12-22, less in the frame in which a character appears, and less in every frame with one**
  ([ADR 0458](../../docs/decisions/0458-what-is-done-in-the-frame-a-character-appears.md)): the thread that loads a model
  also writes its description and lays out its vertices, small models no longer push out characters, and what is dropped
  is taken apart in the background (`source/first-appearance.patch`). In Lua a rig is written and a description decoded
  once (`instances.lua`), an entity is asked for its class once a frame (`autorun/mmdhl.lua`), bones are measured for the
  physics level only where it could be lower (`physics_lod.lua`), and the scene for hair and clothing asks at every
  eighth to eleventh capture who can be seen (`secondary_collision.lua`).
- **2026-12-22, a character's pictures come before it, and its world outlives a corner**
  ([ADR 0460](../../docs/decisions/0460-a-characters-pictures-come-before-it.md)): the clients load a character's textures one
  large one a frame before the host makes it (`mmdhl/pictures.lua`, asked by `mmdhl.Spawn` in `server.lua` and by a wrap of
  Sandbox's `Spawn_NPC`), and the previews of the library and of the bodygroup window wait for them (`ui.lua`,
  `bodygroups.lua`). A character that the server stops sending keeps its instance for ten seconds, the last four of them for
  a minute, without a pose (`carrier.lua`, `instances.lua`, `native_render.lua`). The natives read the archive of the
  textures ahead, and the thread that loads a model no longer uses the frame's workers (`source/loading-thread.patch`).
- **2026-12-24, characters that are alive** (ADR 0536, 0537): the natives give a character breath, looks, blinks, ten feelings with
  a face measured on each model, lips, hands and a body that starts when it is struck ([source/LIFE.md](source/LIFE.md)); a changed
  expression uploads what it moves instead of the whole character; bullet holes no longer take a character off the fast
  path; and with a renderer that shows it a character comes out of the water wet (`source/alive-20261224.patch`). In Lua one
  call a frame says where the camera is (`mmdhl/native_render.lua`), and the water's height is asked for whoever can get wet
  (`mmdhl/secondary_water.lua`).
- **2026-12-24, life and feelings** (the user's request; ADR 0531, ADR 0532): characters breathe, look, feel and speak
  (`mmd_hotloader/lua/mmdhl/life*.lua`, [life.lua](mmd_hotloader/lua/mmdhl/life.lua.md); the motion in
  `source/mmdhl/native/life*.cpp`). It does for this add-on's characters what Enhanced Entity Animation and Expression
  Response (EEER, Workshop item 3667904171) does for the game's models. That add-on is the same author's: its behaviour,
  the meaning of its settings and numbers tuned there were taken over at the author's wish, its files were not. The code here
  is new and MIT like the rest. Plain ragdolls have muscles in the dynamic joints (`life_body.lua`, `anatomy_model.lua`),
  their shoulders the range of real ones, and their elbows no longer fold to the side.

- **2026-12-24, the ragdoll joints and the bullet holes on by default** (the user's request; ADR 0530): the joints with
  limpness 50, real body weights and anatomical joint ranges, as the user plays with them, and shots that tear holes. A
  game that saved the joints' old defaults moves to the new ones once (`mmd_hotloader/lua/mmdhl/anatomy.lua`,
  `A.OLD_DEFAULTS`); the holes needed no move (`damage.lua`, none of its settings is archived).
- **2026-12-24, who is here** (ADR 0529): `mmdhl.CharacterKind(ent)` says what a character is at the moment, and the hooks
  `MMDHLCharacterAppeared`, `MMDHLCharacterChanged` and `MMDHLCharacterGone` say when one comes, changes and goes
  (`carrier.lua`, `instances.lua`). The joints' tick, sweep and fingers and the holes' look at every half second run only
  while there is somebody to run them for.

## Posing a character's own bones from another add-on (ADR 0376)

Source's bone tools see a character's 58 carrier bones; its other PMX bones (hair, clothing, accessories) take a pose
through these functions. `index` is the PMX bone's number from 0; a pose is
`{translation = {x, y, z}, rotation = {x, y, z, w}, scale = {x, y, z}}` against the bone's parent (PMX units; scale 0
to 100, 1 when left out).

| Function | Realm | What |
|---|---|---|
| `mmdhl.GetPoseBones(ent)` | both | Every PMX bone: `index`, `name`, `english`, `parent`, `body` (0 none, 1 follows the bone, 2 moved by the physics), `driven` (the carrier drives it: Source's bone tools pose it) |
| `mmdhl.GetManualBonePose(ent, index)` | both | The bone's pose, or nil at rest |
| `mmdhl.SetManualBonePose(ent, index, pose)` | server | Sets it (a pose at rest or nil clears it), networked, saved and duplicated; false for a bone outside the model or a pose out of range |
| `mmdhl.ResetManualBonePoses(ent[, list])` | server | Clears the listed bones, or all |
| `mmdhl.GetPoseBoneMatrix(ent, index)` | client | The bone's world matrix as drawn (before its scale) |
| hook `MMDHL.ManualBonePose(ent, index, pose)` | server | After each change; `pose` nil when cleared |

The bones below a posed bone follow its pose and scale, up to the next bone the carrier drives: a pose holds the
physics bones below it, and a posed physics bone the ones above it too, out of the hair and clothing physics. Poses on
the bones the carrier drives do nothing: pose those with the carrier's own bones.

### Alive 5

The [native interface](source/LIFE.md) describes how Face Poser captures a visible expression. [The life layer](mmd_hotloader/lua/mmdhl/life.lua.md)
also coordinates the hands, head and breathing with the ragdoll joints. The active controller's [server code](mmd_hotloader/lua/mmdhl/sv_active.lua.md)
loads only on the host. See [the source history](source/Source.md) for the native patch order.

### Alive 6

[Injury and breathing](../../docs/decisions/0590-expression-through-a-fall.md) and
[passive movement](../../docs/decisions/0591-impact-and-rest.md) share the existing settings and two
networked mood values. For a first check, follow a hurt NPC through a fall, use Face Poser during
a breath, then resume live expressions. An impact and an ordinary physics gun pickup should look different.
