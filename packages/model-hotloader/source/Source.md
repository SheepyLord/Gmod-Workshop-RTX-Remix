# The Model Hotloader's native source, for the GitHub build

The add-on's four native files in this part's `bin/` (`gmcl_mmdhl_win64.dll`, `gmsv_mmdhl_win64.dll`,
`mmdhl_runtime_win64.dll`, `mmdhl_worker.exe`) are built from `mmdhl/` on GitHub by the RTX package's
workflow (R16, ADR 0107), with the add-on's hash records for them (`native_policy.lua`,
`mmdhl-native-release.json`) regenerated in the same run, so the package carries no native file made on
a local machine. `lib_coacd.dll` is CoACD's own wheel build, which the workflow downloads (ADR 0106).

## Source identity

- Origin: https://github.com/SheepyLord/Gmod-Model-Hotloader-with-Vulkan (MIT), commit
  `ecd7c426c0b50fa3b92cb882059ac46842912f3a` ("Version 2.3.1"), **with the staged, uncommitted changes**
  of its author's worktree `wt-full-textures-props` (branch `feat/gravity-buoyancy-settings`): the
  buoyancy and secondary-water work (`SetSecondaryWater`, `SetSecondaryBuoyancy`, `secondaryGravity`)
  that the shipped 2.3.1 natives export and the packaged add-on uses. No commit holds those changes.
- The worktree had every change staged and none unstaged, and no source file there was newer than the
  shipped `gmcl_mmdhl_win64.dll` (2026-10-26 16:21:10 -0700): the files here are that index's blobs, the
  source of the shipped build (whose five native files were byte-identical to that worktree's
  `build\bin\Release`).
- `mmdhl/` holds what the native build reads: `CMakeLists.txt`, `dependencies.lock.json`, `native/`,
  `shaders/`, the C++ tests and fixtures in `tests/` (CMake declares those targets), the scripts the
  build runs (`scripts/bootstrap.py`, `patch-bullet-threading.py`, `native_manifest.py` with
  `compatibility_profiles.py`, `shaders.py`, `fixtures.py`, and the origin's `build.ps1` for its recipe),
  the licences of the dependencies (`licenses/`, `THIRD_PARTY.md`), `LICENSE` and `README.md`. Left out:
  the Lua add-on (this part ships it in `mmd_hotloader/`), the add-on's Python and Lua tests, the DXVK
  renderer and its patches (the package's runtime is Remix), documentation.
- `staged-changes.patch` is `git diff --cached` of the ten vendored files that differ from the commit;
  `provenance.json` lists every file's size, SHA-256 and git blob as they were copied (R16), those ten
  paths, and the shipped release record.

## Changes made here (R19)

`r19-changes.patch` holds this repository's own changes to the copy, made for the pre-release review
(docs/handover/R19-review.md, R19-H-report.md); applied to the copy `provenance.json` describes, it gives
`mmdhl/` as it is now. They are not in the origin repository:

- **MH-01:** a model reads its textures and other dependencies only inside its import root (its folder, the
  tex and textures folders near it, or the Steam Workshop item it lies in); `..` inside it still works
  (`native/dependency_scope.*`, `assets.cpp`, `props/import.cpp`, `props/material_overrides.cpp`,
  `props/texture_resolver.hpp`).
- **MH-02:** remembered file-access folders are keyed on the requesting script the module finds on the Lua
  stack, not only on the label a script reports (`file_access.*`, `module.cpp`).
- **MH-04 and MH-06:** a model loaded in the game checks its size against the memory free for loading before
  it reads anything (`runtime.hpp` `LoadBudget`, `assets.cpp`), and loads and checks still running stop at
  their next step when the module closes (`module.cpp`).
- **MH-05:** remote collision shapes go when no frame has named them for a minute, within a byte and count
  budget, and the client is told to ask for them again (`scene_share.*`, `module.cpp`).
- **F-03:** `scripts/bootstrap.py` fetches the locked commits with git instead of GitHub's archives.
- The C++ tests for these, and `THIRD_PARTY.md`'s sentence on the bootstrap.

## Changes made here (2026-11-10: import progress)

`import-progress.patch` holds this repository's changes for the user's report of 2026-11-10 (a static prop's physics
took long with no percentage; [handover](../../../docs/handover/hotloader-import-report.md),
[ADR 0152](../../../docs/decisions/0152-hotloader-imports-fast-by-default-and-props-drawn-without-render-meshes.md));
applied after `r19-changes.patch`, it gives `mmdhl/` as it is now. Not in the origin repository:

- `native/props/collision.cpp`: detailed collision's percentage. CoACD 1.0.14 has no progress callback, but at log
  level `info` its logger (spdlog's Windows console sink, `GetStdHandle` and `WriteFile`; the wheel's DLL links its
  C runtime statically) writes each decomposition pass to standard output. Before the DLL loads, standard output
  becomes a pipe (`CoacdProgress`), a thread reads the passes, and the stage's percentage follows them: a piece
  finished in pass N is 2^-N of the mesh, so the finished shares add up to 1 at the end; the merge down to 16 hulls
  logs nothing and is estimated from the number of pieces it merges. Afterwards the log is turned off and standard
  output put back. Without the pipe the stage reports as before (no percentage). Windows only; the Linux build is
  unchanged.
- `native/worker.cpp`: an import with detailed collision (and a part preset with it) shows that stage over 10-95 %
  of its bar instead of 65-86 % (`detailedShare`), since it is nearly all of the import's time.
- `native/assets.cpp`, `native/rig.hpp`: `prepareSourceMaterials` takes an optional progress callback; a character
  import reports "Preparing Source materials" per material (71-93 %), and its textures over 10-70 % (was 10-90 %,
  with the materials at a fixed 91 %), as measured on a 24-material character (2.2 s and 0.9 s of 3.3 s).

The Lua side of the same report is in the add-on in `../mmd_hotloader`: static props draw their meshes themselves
(no `GetRenderMesh` entity: the importer's preview crashed queued rendering), and detailed collision serves one
import instead of being a remembered default.

## Changes made here (2026-11-16: back-face copies)

`backface-twins.patch` holds this repository's changes for the user's report of 2026-11-16 (a black patch on an imported
character's skirt under RTX; [handover](../../../docs/handover/backface-twins-report.md),
[ADR 0228](../../../docs/decisions/0228-back-face-copies-deform-with-the-layer-facing-outside.md)); applied after
`import-progress.patch`, it gives `mmdhl/` as it is now. Not in the origin repository:

- `native/backface_twins.hpp` (new): a model's back-face copies, parts whose triangles lie on another part's points with
  the opposite winding (MMD's `X+` layers), found at load; for each pair of parts, which layer faces outside, voted by rays
  along each layer's normals through a coarse occupancy grid of the rest mesh, else by the parts' names; each copy vertex
  then takes the skinning (type, bones, weights, SDEF parameters) of its twin on that layer (`weldBackfaceTwins`), and
  per vertex morph the offsets that keep it with its twin (`buildTwinMorphFixes`).
- `native/runtime.hpp`: `Model::twinLeads`, `twinMorphFixes` and the `twins` report.
- `native/model.cpp`: `parse` welds the copies after `validateNumbers` and gathers only the twin vertices' morph
  offsets; `Instance::publish` applies the morph corrections with each vertex morph; `buildGpuSkin` counts them in the
  bone boxes' reach.
- `tests/backface_twin_tests.cpp` (CTest `backface_twins`) and its target in `CMakeLists.txt`: the outside vote, a vote
  that overrules a misleading name, the names deciding an open pair, a pair left alone, the morph corrections, the same
  result at every load, a same-wound overlay that is not a copy; with a real PMX it checks named welds and that every
  weld holds under a random pose.

## Changes made here (2026-11-16: the mesh separator)

`separator.patch` holds this repository's changes for the user's request of 2026-11-16 (a mesh separator: a piece of a
character or a vanilla model becomes a prop with generated physics; [handover](../../../docs/handover/mesh-separator-report.md),
[ADR 0232](../../../docs/decisions/0232-the-mesh-separator.md)); applied after `backface-twins.patch`, it gives `mmdhl/`
as it is now. Not in the origin repository:

- `native/props/mesh_prop.hpp`, `native/props/mesh_prop.cpp` (new): the worker's job kind `mesh`. `meshAsset` builds a
  static prop from the triangles a request carries (positions around the piece's origin, normals, UVs, a material per
  triangle), every field checked: materials keep only the fields the bundle format knows, a texture named by its content
  hash is embedded unchanged from the character cache (a missing one is a warning), `source_material` (the Source
  material the part was drawn with) is kept when it is a plain relative path, the parts are grouped by material in
  chunks of 60,000 indices, zero normals take their faces', tangents come from the UVs.
  `automaticCollision` picks CoACD for a closed piece, 12 units across or more, that fills between 2 and 55 percent of
  its fast hull (a ring, a bow) and the fast hull otherwise (small pieces, compact pieces, open shells, a sheet with its
  back-face copy); `measurePiece`
  measures the open edges, the enclosed volume and the hull's.
- `native/worker.cpp`: `meshProp` (a name of 1 to 60 characters, collision `auto`, `hull` or `balanced`, the prop
  saved like a derived one, `separated_from` in its info) and the dispatch of `mesh` jobs; a `mesh` job's status names no
  source.
- `native/module.cpp` (client): `SeparatorMesh(instance, posed)`, the instance's visible parts as one mesh for selecting:
  a JSON string with each part's slot, name, public material, texture hash and triangle ranges, then the positions (the
  drawn world positions or the rest positions at its scale) and the outward counter-clockwise corners as Lua tables
  (GMod's JSON reader stops arrays at 15,000 entries); `PropFromMesh(request[, instance])`,
  which fills a character's piece from the instance (current or rest pose, around the bounds' centre, each part's
  material with its texture hash and its public material as `source_material`) and starts the `mesh` job; it returns the
  job and the centre.
- `tests/mesh_prop_tests.cpp` (CTest `mesh_prop`) and its target in `CMakeLists.txt`, with `mesh_prop.cpp` in
  `mmdhl_props_import`: two boxes keep their materials, embedded texture and source materials through save and load; a
  missing texture warns; a concave closed ring gets CoACD, the same ring a tenth of the size, an open sheet and a sheet
  with its back-face copy the fast hull; indices, materials, paths, numbers and texture references out of range are refused.

## Changes made here (2026-11-16: the repository review's fixes)

`review-fixes.patch` holds this repository's changes for the bug and security review of 2026-11-16 (its findings 6,
9, 11, 18, 25, 26, 27 and 28 on these natives); applied after `separator.patch`, it gives `mmdhl/` as it is now. Not
in the origin repository:

- **Cache textures (finding 6):** `native/cache_png.hpp`, `native/cache_png.cpp` (new): the game modules decode a
  cache texture (`textures/<sha256>.png`) only when it starts with the PNG signature and an IHDR chunk, with stb_image
  built with PNG alone (`STBI_ONLY_PNG`, static in that file) into zero-filled buffers; `assets.cpp`'s
  `prepareSourceMaterials` and `loadAsset` use it. Decoded as a TGA, an 18-byte header in such a file made "pixels" of
  the game's old heap (stb's short reads, CVE-2023-45663) in a Source texture any server could read back.
  `assets.cpp`'s own all-format copy (the importer's) allocates zero-filled buffers too.
- **Manifests (finding 9):** `assets.cpp`: `prepareSourceMaterials` checks the manifest's `materials` and `textures`
  (arrays of objects of one length) before it indexes either, and its two-argument form (`StartSharedMaterialBuild`,
  the end of `loadAsset`) first runs `loadAsset`'s identity checks (`checkManifestIdentity`); `loadAsset` also
  requires one entry per model material in both lists. Read through nlohmann's const `operator[]`, a crafted manifest
  read out of bounds. `native/json_assert.hpp` (new), included first in every C++ file of this project's targets
  (`CMakeLists.txt`, `/FI` or `-include`), makes nlohmann's `JSON_ASSERT` throw in release builds.
- **Back-face copies (finding 11):** `native/backface_twins.hpp`: a point set shared by more than 16 triangles is a
  stack of copies, not a lining, and is left out; a model whose point sets still pair more than two twin triangles
  per triangle, or more than 4,096 pairs of parts, is not welded. The pairs were all kept: 2 x 16,384 copies of one
  triangle listed 268 million. `native/runtime.hpp`: `TwinReport::stacked` and `limited`.
- **Absolute paths (finding 18):** Reload's source registries leave `garrysmod/data/mmd_hotloader`
  (`sources.local.json`, `static/sources.local.json`), which any server's scripts read, for
  `%LOCALAPPDATA%\ModelHotloader\sources\<16 hex digits of the cache's path>\characters.json` and `props.json`
  (`assets.hpp`/`assets.cpp`: `sourceRegistryPath`, `recordSource`, `moveSourceRegistries`), moved there once with
  the copies set aside beside them, when the client module starts and on first use; the worker (`worker.cpp`), the
  deletions (`assets.cpp`, `props/core.cpp` `deleteBundles`, `prop_bindings.cpp`) and `module.cpp` (`Reload`,
  `PropReload`, and `GetSourcePaths`, new, for the library's lists) use them there. Connected to a server this game
  does not host, the client module gives Lua no absolute path: `GetInstallationInfo` and `PollInstallationProbe`
  name files `<game>\...` (the installation check compares those as before), `PollPackageExport` relative to the game
  folder, `GetSourcePaths` the file names, `PollJob` no folder of the job's and, for a Reload, none of the source's
  (`installation.hpp`/`.cpp`: `gameRelativePath`, `gameRelativeIdentity`, `withoutFolders`). The module tells by
  `localServerRealm()`, the server realms this process runs: none when the server is another machine.
- **Remote collision shapes (finding 25):** `native/scene_share.cpp`: an empty `Triangles` or `Convexes` shape and
  coordinates beyond 1e6 are refused, and published speeds are capped at 1e5; `native/secondary.cpp`: a scene
  shape with nothing to collide with adds no body (Bullet's tree over zero triangles wrote through null).
- **Shadows (finding 26):** `native/renderer.hpp` `sourceEntityIndex`: `RegisterSourceShadow` takes entity indices
  0 to 16,383 only (`module.cpp`, `renderer.cpp`): `GetClientEntity` refuses only negative ones.
- **File access (finding 27):** `native/file_access.cpp` `grants()`: the opaque id `FileAccessRevoke` takes, the
  folder's own name (`…\Models`) and when it was remembered and last used, nothing a request could reuse (the label,
  the script and the folder were the key a remembered folder is matched by).
- **Zstandard (finding 28):** `native/props/zstd_decode.cpp`: a Huffman description of more than 255 weights is
  refused; the implied last weight was written one byte past the decoder's array.
- **Tests:** `tests/import_error_tests.cpp` (a TGA cached as a PNG, unmatched material lists, a manifest that is not
  its own content address, one naming more materials than its model, the registry outside the cache, its move and
  its damaged copies), `tests/character_import_tests.cpp` (the registry's place), `tests/backface_twin_tests.cpp`
  (a stack of 2 x 16,384 copies in under 250 ms and 32 MB, the 16-triangle limit, a model of stacks),
  `tests/actor_tests.cpp` (empty and far shapes, capped speeds), `tests/native_tests.cpp` (an empty shape adds no
  body, the entity index), `tests/installation_tests.cpp` (game-relative paths), `tests/file_access_tests.cpp` (the
  grant list's keys), `tests/props/blend_tests.hpp` (the review's 25-byte Zstandard frame). CTest gives every test
  `MMDHL_SOURCES_DIR` in the build folder.

## Changes made here (2026-11-21: Workshop installs below normal priority)

`install-priority.patch` holds this repository's change for the user's report of 2026-11-21 (a freshly subscribed pack
of characters made the game lag at each model and installed slowly; [handover](../../../docs/handover/pack-install-report.md),
[ADR 0255](../../../docs/decisions/0255-workshop-models-install-several-at-once.md)); applied after
`review-fixes.patch`, it gives `mmdhl/` as it is now. Not in the origin repository:

- `native/module.cpp`: `BackgroundWork`, a guard that sets the thread doing a Workshop package's install work to
  `THREAD_PRIORITY_BELOW_NORMAL` and gives it its priority back when the work ends (the pool thread goes back to the
  pool as it came). Only the CPU priority: Windows' background mode (`THREAD_MODE_BACKGROUND_BEGIN`), tried first,
  also lowers I/O and memory priority to very low, and held a large character's check (a gigabyte of Source
  materials written) to a tenth of its speed beside others. `CommitSharedFile`'s commit (inflate,
  SHA-256, write) and `StartAssetCheck`'s check (for a character `loadAsset`: its texture hashes, alpha coverage,
  Source materials and fit) run under it: the add-on now runs several side by side. A spawn's load (`RequestAsset`)
  keeps the game's priority.

## Changes made here (2026-11-25: bodies without a bone)

`boneless-bodies.patch` holds this repository's change for the user's report of 2026-11-25 (a ragdoll's MMD physics
started far from the model at a spawn and at Reset physics; [handover](../../../docs/handover/boneless-bodies-report.md),
[ADR 0266](../../../docs/decisions/0266-a-body-without-a-bone-starts-with-the-character.md)); applied after
`install-priority.patch`, it gives `mmdhl/` as it is now, except the generated fixture below. Not in the origin
repository:

- `native/secondary.hpp`, `native/secondary.cpp`: each rigid body has a frame bone (`Rigid::frame`, set by the new
  `buildFrames` when the physics is built): its own bone; for a PMX body without a bone, the bone of the nearest body
  with one through the authored joints (shortest paths over rest distances), else the Source root; a body the world
  holds through a joint keeps none, as before. `animatedPose(body, skin)` (`skin[frame] * initial`) replaces
  `bone>=0 ? skin[bone]*initial : initial` everywhere a body is placed from the animation: the reset (`follow`), the
  follow-bone bodies and the anchors of the presentation (`present`, `presentAsync`, `readSolved`,
  `buildAttachments`), the diagnostics. Before, a body without a bone was placed at its rest transform in the instance
  frame, the map's origin for a client carrier, at every reset.
- `native/secondary_quality.cpp`: the same in the lightweight mode's display (`stepSimplified`), the quality blend
  (`setQuality`, `blendQualityPresentation`) and `resumeQualityPose`.
- `tests/boneless_body_tests.cpp` (CTest `secondary_boneless_bodies`) and its target in `CMakeLists.txt`: with both
  CPU backends, a character lying 3,000 units from the origin starts every body and joint as the same start at the
  origin would, at the first pose, at Reset physics and after a teleport, and its follow-bone body without a bone rides
  on its head.
- `scripts/fixtures.py`: `make(..., boneless=True)` adds dynamic bodies without a bone beside the hair chain, each
  jointed to its hair link and to the next, a dynamic helper without a bone jointed to the head and a follow-bone body
  without a bone jointed to the helper (they collide with nothing; only their joints move them); the
  script writes it as `tests/fixtures/native-boneless.pmx` (9,793 bytes, SHA-256
  `986ea8adce6064c701192ee5784b61dd34654425e630c7267f328b53bbe1ed15`). The other
  fixtures are byte for byte as before.

## Changes made here (2026-11-30, carrier bone capture)

`carrier-bones.patch` applies after `boneless-bodies.patch`. The client module
reads an indexed carrier's current bone cache through Source's renderable interface.
It fills the Lua matrices that physics and water read and holds the rotation and
position of each bone on the instance until the same frame's presentation batch.
`native/presentation_matrix.hpp` supplies the conversion for both input paths.
The matrix checks in `tests/native_tests.cpp` cover column scale, rotation,
translation, the fourth row and a collapsed bone.

## Changes made here (2026-12-01: the code validation's fixes)

`validation-fixes.patch` applies after `carrier-bones.patch` and gives `mmdhl/` as it is now. It holds this
repository's fixes of findings H3 and H4 of the code validation of 2026-12-01 ([report](../../../docs/handover/validation-fixes-report.md)).
Not in the origin repository:

- `native/assets.cpp`: the cleanup queue (`cleanup.json`) is read, changed and written back one writer at a time
  (`CleanupQueueLock`: the named mutex `Local\ModelHotloader-cleanup-queue` on Windows, `flock` on
  `<cache>/cleanup.json.lock` elsewhere, as the picked-models store does), around `retainCacheFiles` and
  `deleteAssets`. Up to four asset checks, the worker's imports and a deletion had read and written it at once, and a
  lost update could put a kept model's files back on the queue for the next start to delete.
- `native/assets.cpp`, `native/assets.hpp`, `native/module.cpp`: `transientCheckFailure`. `PollAssetCheck` reports a
  check that failed for a reason outside the model's files (an `io.*` import error other than `io.missing`, `memory`,
  `std::bad_alloc`, a file-system error of a busy, locked, full or failing disk, or the module closing) as `busy`
  instead of `invalid`; `workshop.lua` deletes the manifest of an `invalid` model only. A refused load budget is an
  import error coded `memory`.
- `native/assets.cpp`, `native/runtime.hpp`: `hash` takes an optional stop flag and hashes in 16 MB steps, ending
  between them once the module closes; `loadAsset` passes its flag for the model's and each texture's hash, so a map
  change waits for one step rather than a whole hash.
- `tests/native_tests.cpp`: four threads retaining their own paths at once, 25 times, leave exactly the others in the
  queue. `tests/import_error_tests.cpp`: the `memory` code and the busy or invalid answer for each kind of failure; a
  hash with its stop flag set ends, and one without gives the same hash.

## Changes made here (2026-12-04: GMall scene collision guard)

`scene-collision-guard.patch` applies after `validation-fixes.patch`. The field game's gm_gmall_2
`PureClass` dump showed the scene capture's VPhysics query calling a collision shape's pure virtual
slot 2. `native/bridge.cpp` now checks that method before either mesh reader calls it, locating
VPhysics's unique MSVC pure-call stub in the loaded DLL. If the stub cannot be found uniquely,
the reader accepts only the compact-surface class made by VPhysics itself. Both scene capture
and physics mirroring report `unsupportedCollides`; the observations reset with the physics
environment. `native/engine_abi.hpp` names `BBoxToCollide` for the conservative fallback. The review of
the same day reads the shape's table through a guarded read (a page that is gone is a skip, not a fault),
requires the table and its slot 2 to lie in VPhysics's own image, and returns the first eight skipped shapes'
owners and positions as `unsupported`, which `mmdhl/secondary_collision.lua` names on the console.
[ADR 0337](../../../docs/decisions/0337-skip-vphysics-pure-virtual-collisions-in-scene-capture.md)
and [the handover](../../../docs/handover/gmall-pureclass-report.md) retain the stack and map checks.

## Changes made here (2026-12-07: bone scale and pinned bones)

`bone-tools.patch` applies after `scene-collision-guard.patch` and gives `mmdhl/` as it is now. It holds this
repository's changes for the rest of GitHub issue 29 ([ADR 0376](../../../docs/decisions/0376-bone-scale-and-a-characters-own-bones-for-posing-tools.md),
[report](../../../docs/handover/issue29-bone-tools-report.md)). Not in the origin repository:

- `native/presentation_matrix.hpp`: `presentationBone` reads a bone matrix as rotation, position and the length of each
  column; a column of length 0 takes its direction from the other two, two or three gone keep a given rotation, a
  mirrored basis reads as the rotation nearest it. `presentationTransform` keeps the rotation it always read.
- `native/module.cpp`: both capture paths keep each bone's scale (a collapsed bone takes its parent's rotation as at
  rest, else its own last one) and hand it to the presentation; `SetBonePose` takes an optional `scale` (0 to 100);
  `GetState` and `SetState` carry it; `GetAlignmentProbe` reports each bone's scale, checks vertices with the part
  scales and lists the pinned and manually scaled bones.
- `native/physics.cpp`, `native/runtime.hpp`: `submitPresentationPose` with scales (`presentationScales`, kept only
  while one differs from 1); `setBonePose` with a scale; `updatePins` (the dynamic bones below a posed bone, and a
  posed dynamic bone with the dynamic bones above it), a changed set rebuilding the secondary world through `reset`.
- `native/model.cpp`: `Instance::bonePostTransforms`, each PMX bone's part scale (the carrier bones' scales gathered
  down the carrier's own bones, for the PMX bones they drive and those hanging from them, a manual scale inside it) folded into the palette after the rigid pose, and the
  same scales blended by weight for vertices skinned from the rigid transforms; `boneBodyKinds`, each bone's rigid
  body kind, which `AssetInfo` adds to its bone list (`module.cpp`; not in `Model::info()`, whose hash is the asset's
  id, and not computed in the module, which would link nanoem into it).
- `native/secondary.cpp`: a pinned bone's body is a follower, and a pinned spring bone counts as controlled.
- `tests/bone_scale_tests.cpp`, `tests/pinned_bone_tests.cpp` (CMake targets `mmdhl_bone_scale_tests` and
  `mmdhl_pinned_bone_tests`, tests `bone_scale` and `pinned_bones` on `native-chain.pmx`), and `tests/native_tests.cpp`'s
  collapsed column, which is now read instead of refused.

## Changes made here (2026-12-17: physical fingers)

`physical-fingers.patch` applies after `bone-tools.patch` and gives `mmdhl/` as it is now. It holds this repository's
P1 of the physical fingers for Model Hotloader ragdolls, off by default
([ADR 0419](../../../docs/decisions/0419-physical-fingers-for-hotloader-ragdolls.md),
[plan](../../../docs/handover/physical-fingers-plan.md), [report](../../../docs/handover/physical-fingers-report.md)).
Not in the origin repository:

- `native/hands/core.hpp`, `native/hands/solver.cpp`: the finger solver, plain C++ on LinearMath. Substepped XPBD
  (at least 240 substeps a second, at most 16 a frame and 8 in a frame slower than 30 a second): each segment a small
  rigid body, the hand kinematic, two passes a substep of joints, limits and contacts; the passive moments (relaxed
  rests moved by the wrist, stiffness, exponential ends, the MCP-PIP and PIP-DIP couplings as elastic elements, a
  damping ratio of 0.6) and gravity as each joint's moment, implicit in its spring and damper, acting on the joint's
  subtree; contacts against triangles from the side a segment came from, with friction, a pad allowance and pairs that
  begin inside left alone or pushed out slowly; the thumb against the fingers and the fingers against the palm; sleep.
- `native/hands/hands.hpp`, `native/hands/hand_model.cpp`: a character's hands from its carrier rig and mesh: the 15
  finger segments of the carrier's finger bones, their flexion and spread axes, lengths (the last from a tip bone or
  the mesh), capsules from each segment's own vertices, the passive constants, a palm box and the bones each hand
  owns; `physicsMovedBones`, the bones hair and clothing physics moves.
- `native/hands/system.hpp`, `native/hands/system.cpp`: an instance's hands (`Instance::hands`): each frame the hand's
  drawn transform, the posed targets and what is near the fingers (every Model Hotloader character's drawn triangles
  near them, its own body included less its own hand, hair and clothing the physics moves and hidden parts, each
  bone's triangles in pieces of at most 96; the map's triangles; the entities Lua reports, rigid or skinned), the
  drawn palm lifted out of what it sank into (at most 3 cm, eased), and the finger bones' local rotations for
  `evaluatePose`; a real-time clock, a hand that jumps starting again.
- `native/hands/map.hpp`, `native/hands/map.cpp`: a Source map's world brushes, displacements and static props from its
  collision lumps (adapted from this repository's MIT `glass/native/bsp.cpp`), bounded reads; `native/hands/bvh.hpp`,
  `native/hands/bvh.cpp`: a triangle tree for box queries; `native/hands/lzma/`: the LZMA SDK's decoder (public domain,
  byte-identical to the repository's `third_party/lzma`; its README names the hashes), its own static library
  `mmdhl_lzma`.
- `native/runtime.hpp`, `native/model.cpp`: `PoseHooks::override`, called by `evaluatePose` after a bone's Source or
  physics pose, which `Instance::evaluate` sets while the instance has usable hands; `native/physics.cpp` includes the
  hands' header for the instance's destructor.
- `native/module.cpp`: the client bindings `SetHands`, `GetHandsInfo`, `SetHandsEnvironment`, `SetHandsProps`,
  `HandsMissingMeshes`, `HandsSetMesh`, `HandsLoadMap`, `HandsMapState` and `HandsStaticProps`; `PrepareFrame` steps an
  instance's hands after its pose arrives and evaluates the pose again when they changed it.
- `native/rig.cpp`: the fitter option `palmHands` (a spawn's option, so the rig's key changes with it): each hand
  body's hull points past the knuckles brought back to the knuckles' plane, so the hand rests on its palm.
- `tests/hands_solver_tests.cpp`, `tests/hands_map_tests.cpp`, `tests/hands_model_tests.cpp` (CMake targets
  `mmdhl_hands_solver_tests`, `mmdhl_hands_map_tests`, `mmdhl_hands_model_tests`; tests `hands_solver`, `hands_map`,
  `hands_model`) and their targets in `CMakeLists.txt`.

## Changes made here (2026-12-21: Proton, without Windows' Compression API)

`proton-compression.patch` applies after `physical-fingers.patch`. It holds this
repository's change for GitHub issues 33 and 48 ([ADR 0379](../../../docs/decisions/0379-garrys-mod-under-proton.md),
[report](../../../docs/handover/proton-hotloader-report.md)). Not in the origin repository:

- `native/sharing.cpp`: under Wine (ntdll exports `wine_get_version`) the codec never opens Windows' Compression API,
  which Wine's `cabinet.dll` lacks (`CreateDecompressor` is ordinal 40; Proton ended the game at the first map with
  `unimplemented function Cabinet.dll.40`). Compressed blocks are read with `decodeCompressionApiBuffer`, the portable
  decoder the non-Windows build uses, and new blocks are stored raw, which every release reads. On Windows every block
  goes through Windows' API as before.
- `native/xpress_huffman.cpp`: the decoder refuses a stream that ends early instead of reading up to 8 zero bytes past
  its end, and reads a chunk that `Compress()` stored as it is (its length is the size of its data). Windows does both.
- `CMakeLists.txt`: the Windows runtime also builds `native/xpress_huffman.cpp`, and `mmdhl_xpress_tests`
  (`windows_packed_models`) builds and runs on Windows too.
- `tests/xpress_tests.cpp`: the shipped packages block by block; hand-written streams (every form of a match's length,
  matches over a 64 KiB block's end, stored chunks, streams cut anywhere, sizes that lie); on Windows also data of many
  kinds packed by Windows, whole and damaged, a count of the calls that show every compressed block going through
  Windows' API, and a second process whose runtime sees what Wine shows it: a `cabinet.dll` whose Compression API
  functions end the process. Files packed on each side open on the other.

The test reads the packages from `addon/data_static/mmdhl/files`, which this copy of the source does not hold: extract
the part's `mmd_hotloader/data_static/` there first (`tools/inputs.py extract`).

## Changes made here (2026-12-21: nothing held while Lua may run)

`lua-safety.patch` applies after `proton-compression.patch`. It holds this repository's
fixes from the security review of 2026-12-21 for native functions that kept a character, a preview or a lock while Lua
could run ([ADR 0454](../../../docs/decisions/0454-nothing-of-a-modules-state-held-while-lua-runs.md),
[report](../../../docs/handover/security-fixes-report.md)). Not in the origin repository:

- `native/module.cpp`: a pose comes in a plain table, read without metamethods (`rawIndex`: `SubmitSourcePose`,
  `SubmitPresentationPose` and the two batches), so no Lua runs between finding the character and using it.
  `SeparatorMesh` reads the whole mesh before it pushes anything. `PollPackageExport` and `HandsMissingMeshes` push
  after their lock is given back. `DrawInstance` asks whether the override materials are translucent before it finds the
  character; an override that is missing still stops the draw only when a drawn part uses it.
- `native/runtime.hpp`, `native/physics.cpp`: `DrawScope`. Drawing can run Lua (a material's proxies at its first use
  and at every bind), and that Lua may remove the character being drawn, clear the map's or close the preview that
  holds it. While a draw runs, what is taken away is kept, and freed when the outermost draw ends, an instance before
  its world (`retireWorld` for previews and editors). Without a draw it is freed at once, as before. A world that ends
  is no longer the one its realm's calls are bound to, if a Lua error left it bound.
- `native/renderer.cpp`: every draw is one scope; a shadow's material groups are shared with the draw that reads them.
- `tests/draw_scope_tests.cpp` (CMake target `mmdhl_draw_scope_tests`, test `draw_scope`) and its target in
  `CMakeLists.txt`.

## Changes made here (2026-12-21: bullet holes, phases 2 to 4)

`bullet-damage.patch` applies after `lua-safety.patch`. It holds phases 2 to 4
of the plan for GitHub issue 41 of the RTX package, bullet holes in imported characters' clothing, off and not
announced until 2026-12-24, on by default since (ADR 0530) ([ADR 0444](../../../docs/decisions/0444-bullet-holes-painted-by-the-hotloaders-natives.md),
[ADR 0448](../../../docs/decisions/0448-bullet-holes-from-the-games-hits.md),
[ADR 0451](../../../docs/decisions/0451-a-hit-painted-later-is-traced-in-the-pose-it-was-made-in.md),
[ADR 0453](../../../docs/decisions/0453-bullet-holes-before-anyone-turns-them-on.md),
[plan](../../../docs/handover/issue41-hotloader-damage-plan.md), reports for
[phase 2](../../../docs/handover/issue41-phase2-report.md), [phase 3](../../../docs/handover/issue41-phase3-report.md)
and [phase 4](../../../docs/handover/issue41-phase4-report.md)).
Not in the origin repository:

- `native/damage.hpp`, `native/damage.cpp`: a shot on an instance. The model's triangles in chunks of at most 64 that lie
  near each other at rest, grouped by the bone that moves each triangle's first vertex most (built once a model); each
  chunk's rest box posed with that bone's rest-to-world map from the snapshot's bones (the physical fingers' formula)
  and grown, once a shot however often it searches (`PosedChunks`), so a shot tests only the chunks its line passes; exact
  tests on the snapshot's drawn positions, both windings, of the triangles RTX Remix draws (the alpha cut) of visible
  parts. The first drawn surface is the hit; the
  first surface of a tearable part within `through` (8 units) behind it starts the cut, so a bare arm in front of a
  shirt lets the shirt tear and a shot into a face leaves the back of the head alone. The boxes take a bone's scale too
  (`Instance::bonePost`). Each candidate triangle's UV footprint is rasterized (`OnTexture`: each row's texels from its
  edges); every texel takes its 3D point and is cut by its distance
  to the shot's line (a soft edge of at least most of a texel, a ragged edge from three waves around the line that begin
  at a direction of the body's root, not of the world's: `Ray::side`), within the depth behind the first tearable
  surface, and darkened over a fringe beyond the hole; holes add up. Texels no
  triangle of the part covers (UV gutters) within a texel of a painted triangle take its nearest point, so a hole across
  a UV seam stays open under bilinear filtering. The triangles a shot reaches join the part's damaged set with a new
  revision, a number no other list ever had (`nextRevision`: the renderer keeps buffers by it, and a cleared character's
  next record must not start over); only the touched rectangle is uploaded. What a hole takes grows with its size alone:
  each texel is asked for once a shot, however often a part repeats its texture, the ragged edge comes from a table made
  once a shot, past four million texels looked at triangles are only listed (`cover`, once a part, stops at 256 million),
  and a part whose texture is finer than a hole's edge needs is painted in cells of up to eight by eight of the mask's
  texels (`grainOf`, `Fine`). Parts that tear by
  default (`tearableByDefault`, asked once a model): named for clothing or an accessory, or not named for a body, in
  English, Japanese, Chinese and Korean. Of the words for both in a name the last one decides, but for words of limbs, so
  fingernails, the skin under clothes and faces whose name carries an outfit's stay whole and gloves and earrings tear;
  remarks in brackets do not count; a skin-named part the hair and clothing physics moves is cloth. At most 48 damaged parts and 160 MB of CPU copies per instance; a mask a shot
  made and left untouched is released. Phase 3: `firstPartOnly` (inner layers left whole); `rebuild`, which keeps the
  holes of the shots it is given: each shot remembers the texels it asked for (`PartHit::stamp`), and those of the kept
  ones go into new masks, each part's rectangle uploaded once and the masks swapped in at once, the old ones retired for
  half a second (draws already queued may still name them) and destroyed by `collect`; a part whose new mask the runtime
  refuses keeps the one it has, and every part does when a kept shot was forgotten for want of room; `prepare`, which builds a model's chunk index on a worker thread (a `std::shared_future`
  per model, whose function lets go of the model) so a character's first hit does not wait for it; `setTearable`, the
  parts rule apart from the view. Phase 4: a hit made in an earlier pose (`Earlier`: the carrier's bones beside its root
  then, which way was up, the hit on one of them, a game's word on it) is traced on the character as it stood
  (`PosedTrace`): `evaluatePose` on the kept carrier pose placed by the root now, and the vertices of the chunks the
  search and then the brush look into skinned to it, what a morph or a bone's scale adds going with the strongest bone.
  A hit painted as it happens gives this game's word on it (`clothOf`, `Earlier::Word`; at most 126 rows of eight whole
  numbers): its shot, with the direction its hole's edge begins at; how far along it the first drawn surface lay and the
  cut began, in which part, or that it cut or met nothing; the rule of what tears (`ruleOf`); how far the hole reached
  around and behind; and the model's bones under it, the strongest first; places beside the carrier root's model bone.
  A later trace puts shot and bones there, begins the cut at that depth instead of looking for it again (a rounded line
  passes the rim of the cloth or a fold) and leaves out the triangles on every other bone, which were not cut; so a word
  that names every bone needs no pose, and one that names some finds its hole among those. What a bone too weak to be
  named (.002) holds of a vertex goes to the others. Without a word, by another rule, for a hole that reaches further than the painted one and for bones the list had no
  room for, the bones the hair and clothing physics moves take the shape they have now, or at rest where that hung under a
  gravity clearly nearer to the hit's. A hit as it happens is traced from its carrier bone as the drawn pose has it
  (`drawnShot`), which can be behind the game's own bones.
- `native/rtx_damage_mask_api.h`: the C types of the runtime's `rtxmask_*` exports (runtime patch 0152), a
  byte-identical copy of the runtime's header; `damage.cpp` resolves the exports from the process's `d3d9.dll`.
- `native/runtime.hpp`, `native/physics.cpp`: `Instance::damage`, whose masks go with the instance; the destructor's
  header; `Instance::drivePose`, the carrier-to-model step of `submitPresentationPose` on its own, for a kept pose.
- `native/renderer.cpp`: a part with holes draws twice under RTX Remix, its other triangles as they are and then its
  damaged ones with the part's mask set on the drawing thread (`rtxmask_SetForDraws`, cleared after the draws, with a
  flush); each pass's index lists and buffers are per instance and damage revision; the frozen path's cached meshes are
  never used for a damage pass; `RenderStats().damage` counts both passes.
- `native/module.cpp`: the client bindings `DamageAvailable`, `DamageHit`, `DamageProbe`, `DamageClear`, `DamageInfo`
  and `DamageStats`; phase 3's `DamageRebuild`, `DamageCollect`, `DamagePrepare` and `DamageParts` (each part's name
  and the default rule's answer, for a player's own choice); the hit on its bone in `options.at`; phase 4's fifth argument
  of `DamageHit`, a pose, and the painting game's word in `options.cloth` (one that does not read is none), with the pose or
  without.
- `tests/damage_tests.cpp` (CMake target `mmdhl_damage_tests`, test `damage`) and its target in `CMakeLists.txt`: the
  hit search on made-up meshes (a plane, a two-layer sleeve, a bare arm before a shirt, mirrored UVs, a moving bone, a UV
  seam and a gutter), a mask left untouched released, a rebuild (the new mask alone, the old one retired then destroyed,
  one upload per part; the hole left of two that overlapped, whole; a mask refused; a shot forgotten) and the first layer
  only; a buckle that fills its texture painted in cells, cloth that repeats its texture forty, four hundred and
  thousands of times; a ragged edge measured all the way round; names of parts; revisions
  that never return; a model let go once its index is built; a body skinned by hand (a shirt across two bones, a sash on a
  bone that takes one's turn over, a skirt the physics moves, bare legs) shot standing and painted, texel for texel the
  same, round holes and ragged ones, lying bent with its skirt fallen, caught in a third shape a word says, or kept in a
  pose a little off; shot lying and painted standing; a second shot into the same hole; 64 shots at the very rim of the
  skirt; words that name not every bone, go by another rule, met nothing or come from a smaller hole, words without their
  pose, bones that hold little of a vertex, and what a word may not hold; then the test model `native-chain.pmx` on a moving
  carrier, its fabric swinging, shot as it happens and painted again from the word with its pose and without, and drawn two
  and a half times its size, every box of triangles around what hangs on its bone; with a stand-in for the runtime's
  exports.

## Changes made here (2026-12-22: less in the frame a character appears)

`first-appearance.patch` applies after `bullet-damage.patch`. It holds this repository's
change of 2026-12-22 for the long frame in which a character first appears
([ADR 0458](../../../docs/decisions/0458-what-is-done-in-the-frame-a-character-appears.md)). Not in the origin repository:

- `native/assets.cpp`, `native/runtime.hpp`: `describeAsset` writes what `AssetInfo` tells Lua of a model, once, into
  `Model::described`. `prepareAsset` is `loadAsset` with that text and, on the client, both layouts of the vertices.
- `native/assets.cpp`: `trimModels` drops loaded models that nobody uses: more than eight with 32,768 vertices or more,
  or smaller ones once they have 262,144 vertices together. Before, eight of any size stayed, so a few small models
  pushed out a character. The background threads take apart what is dropped.
- `native/module.cpp`: `RequestAsset` prepares on its own thread, `AssetInfo` hands out the text, and the pool is trimmed
  when a model arrives.
- `native/naming.cpp`: one transliterator for the process, behind a mutex, since several threads describe models now.
- `tests/native_tests.cpp`: the description from eight threads at once, both layouts there before the first instance, and
  the pool's limits.

## Changes made here (2026-12-22: a loading thread that keeps to itself, and pictures read ahead)

`loading-thread.patch` applies after `first-appearance.patch`. It holds this repository's
second change of 2026-12-22 ([ADR 0460](../../../docs/decisions/0460-a-characters-pictures-come-before-it.md)). Not in the
origin repository:

- `native/runtime.hpp`, `native/assets.cpp`, `native/model.cpp`: `layOutVertices` makes both layouts on the thread that
  loads a model, and alone: `InlinePhysicsScope`, and `parallelForSecondary` in `buildGpuSkin`. Since
  `first-appearance.patch` that thread used the workers of the frame. `SetWorkers` replaces those and does not wait for
  loads, so a player with a number of workers of his own could lose the game, though hardly ever: both had to fall into
  the same few milliseconds. The layout takes 23 to 35 ms on one thread instead of 5 to 9, and none of that is the
  game's thread.
- `native/runtime.hpp`, `native/assets.cpp`: `ReadAhead` reads one file at a time on a thread of its own, so that it lies in
  the system's memory when the game needs it.
- `native/module.cpp`: `PicturesRead(asset)`, client only, does that with the archive of a character's pictures and tells
  whether it is over.
- `tests/native_tests.cpp`: vertices laid out without pause while the workers are replaced, and files read ahead, one of
  them not there.

## Changes made here (2026-12-22: a layer beneath holes, and where a cut ends)

`layer-beneath-holes.patch` applies after `loading-thread.patch`. It holds this
repository's third change of 2026-12-22, for the bullet holes, which stayed off and unannounced until 2026-12-24
([ADR 0464](../../../docs/decisions/0464-a-layer-beneath-holes-and-where-a-cut-ends.md),
[report](../../../docs/handover/issue41-beneath-report.md)). Not in the origin repository:

- `native/damage_body.hpp`, `native/damage_body.cpp` (new): `BodyShape`, a model at rest in a search tree of its own, and
  `beneath(surface, triangle)`: what lies behind a triangle's outside: another surface (`Body`), nothing until the body's
  other side (`Hollow`: this clothing is the body), the same in something that is no body (`Shell`: a bag at the side, a
  horn), another layer behind something closed (`Worn`: a hood, a flap of two sheets, a padded coat) or nothing at all
  (`Open`); a lining is `Inside`. The edge of a hem is asked towards the nearest bone.
  `bodyLine`: the line of the body's bones by their MMD names, which tells the body from a hood.
  `Seams`: the vertices that share a place and look different ways, which a layer moves one way.
- `native/damage_skin.cpp` (new): `skinOf(model)`, found once a model on a worker thread: a small even patch of a texture in
  the colour most of the part named for the skin has, or the next such part, or the face, when that is no skin's colour.
- `native/damage.hpp`, `native/damage.cpp`: a hit's damaged triangles are asked what they open onto (`InstanceDamage::look`:
  once for each place of .8 units on a fine mesh, all again when other parts are visible; decided for a layer, the triangles of
  one cloth side by side, its lining left out: all of it from a third of it on, else those beside a hollow one, and no dark
  inside in part, with one look), and `DrawState` says which get a layer, skin or dark, how far in, and the mask that darkens.
  A texel beside the edge of a texture's piece goes with the hole when the triangle that covers it lies elsewhere on the body.
  `bodyEnds`: a cut ends at skin, at clothing that is the body or before the body's other side, and passes hair, hoods, flaps
  and, at any slant, a coat's own lining; `Options::depth` is 12 of a person's units (`InstanceView::person`).
  `HitResult::ends`, and in the word on a hit the flag 8: the body ended this cut. `setLining`: what the player wants beneath.
- `native/renderer.cpp`: two more passes for a part with holes: its triangles with nothing beneath, moved in along their
  normals, in the skin part's material at that patch, or as the cloth itself under the darkening mask, each look with buffers
  and a depth of its own (RTX Remix keeps the texture coordinates of geometry whose positions it knows). `RenderStats().damage`
  counts them.
- `native/module.cpp`: `DamageBeneath(mode)`; the textures' folder; closing waits for the workers.
- `tests/damage_tests.cpp`: a made-up person of tubes and sheets (coat, shirt, skin, linings, prints, cape, skirt, hood, tent,
  a flap over a lined coat, one of two sheets, a bag that stands out over the coat, a jacket in one piece with its lining, a
  collar's edge, a hood's under side, a padded coat, a glove's finger, hair, a strap, a fine mesh and a coarse one): what each opens onto; a cut that ends at the
  skin, at the shirt, passes hair, a hood, a flap and a lining, reaches further on a larger character, and at a slant opens the
  whole hole and nothing of the other side; the layers, whole or not at all, and what becomes of them with another hole, a
  mended one and other clothes; a hole beside another piece of the texture, and one as wide on a fine mesh as on two
  triangles; the word's flag; the skin of made-up models with a texture made for it (painted tights, an eye, a mask, a blue
  one, no texture).

## Lua installation override (R21-B)

`../overrides/installation.lua` replaces the add-on's `mmdhl/installation.lua` through
`tools/workshop.json`'s `--addon-file`; it originated in the Vulkan repository and carries this
repository's local policy. R21-B (ADR 0125) keeps game-build findings only in
`status.compatibility`, outside installation warnings and problem counts. Neither the banner nor
the notice asks players to dismiss an unverified build, a failed or unavailable check, or native
interface/slot/class findings. The installation window omits these findings too; Copy diagnostics
still includes the report. One plain console line in each realm's Lua session names unverified
libraries and findings, after pending libraries settle or reach the retry limit; Recheck does not
repeat it. The native source, binaries, guards and feature gating are unchanged. Missing libraries
still wait, and every other warning remains. The user accepts current and future game updates and
will fix actual failures as they occur; R20's separate new-build validation/evidence-refresh task
is dropped. The origin repository is untouched.

## Changes made here on 2026-12-23

`performance-20261223.patch` applies after `layer-beneath-holes.patch` and gives the current
`mmdhl/` sources. [ADR 0467](../../../docs/decisions/0467-character-loading-and-drawing.md)
describes both the native and Lua changes.

- `native/cutout.hpp` builds the alpha masks in groups of sixteen pixels with a rolling neighbourhood.
  `assets.cpp` and `module.cpp` finish abandoned preview loads and retire duplicate models in the
  shared runtime. A healthy presentation can ask `HasSourceError` without a full diagnostics report.
- `native/model.cpp` and `runtime.hpp` keep only the extra UV components used by the runtime,
  reuse a held expression and group SIMD transforms and bounds. The original nanoem data remains intact.
- `native/renderer.cpp`, `renderer.hpp`, `mesh_topology.hpp` and `vertex_upload.hpp` use the known
  renderer to choose the necessary layouts, index mesh parts in draw order and update a single
  dirty span directly. `native/compatibility.cpp` shares region information within one check.
- `native/physics.cpp`, `secondary.cpp`, `secondary.hpp` and `secondary_quality.cpp` queue the
  Source-controlled pose entries with aliases. `broadphase.cpp` and `broadphase.hpp` omit the world
  ray-query tree where no query uses it. `bridge.cpp` and `scene_shape_cache.hpp` keep contiguous
  shape records while preserving the engine's iteration order.
- **Drawn where they are shown** ([ADR 0519](../../../docs/decisions/0519-a-characters-vertices-are-made-where-they-are-drawn.md)).
  `native/skin_stream.cpp`, `skin_stream.hpp`, `skin_packet.hpp` (new): under RTX Remix a character's vertices are skinned
  where they are drawn. A snapshot holds the bone matrices and what expressions moved, not vertices; the packed layout
  (`Model::streamLayout`) is made while the character loads. `renderer.cpp` groups parts that give a draw the same state into
  one draw, the triangles of an alpha-tested texture that can have a hole apart from the others (`cutout.hpp` `neverCut`,
  `AlphaLevels`, `Model::solidTriangles`). `model.cpp` numbers the parts by what expressions can do to them (`Model::looks`)
  and keeps the way before for everything that needs every vertex. `SetStreamedSkinning` and `SetMergedParts` switch both off.
- `native/model.cpp`, `runtime.hpp`: expression offsets in arrays; `releaseParsedGeometry` frees nanoem's vertices.
  `native/nanoem_backend.cpp`: a character's physics world starts with room for 256 pairs of bodies instead of 4,096.
- `native/jobs.cpp`: eight lanes at most, above normal priority only while a frame waits. `jobs.hpp`: only the runtime's code
  may hand in a background job (`hands/system.cpp` `prepareMap`).
- `native/compatibility.cpp`: the interface check asks the working set about pages.
- **Loaded once, in parts** ([ADR 0517](../../../docs/decisions/0517-a-character-is-loaded-once-and-made-in-parts.md)).
  `native/assets.cpp`: the client and the server of a hosted game share a character's parsed asset (`sharedAsset`), whose
  textures are checked beside the reading; a file of the character cache can be read while another load writes it, and one
  that stays denied is waited for once in ten seconds, not each. `native/sharing.cpp`: `cachedFile` finds a file's size and
  time without opening it, and both ends may give an archive its short name at once. `native/rig.cpp`, `module.cpp`: the
  shared fit; `RequestAsset`, `CollectAssetLoad`, `RequestRig` and `AssetReady` load on threads and answer when a load is
  through; `CacheFile` is `cachedFile` for Lua; `SetMorphWeights` takes an expression's weights from the Lua table itself.
- `native/lua_json.hpp` (new): `DecodeJSON` makes Lua tables of a text. Nothing in the add-on calls it: it reads a number's last
  bits exactly, the game's decoder does not, and one carrier decoded in two ways could be fitted twice.
- `native/pictures.*`, `picture_textures.*` (new): a character's pictures given to the game in strips. Switched off: the
  module does not offer `FeedPictures` until its correction is reviewed and tried with real spawns.
- `tests/skin_stream_tests.cpp`, `loading_tests.cpp`, `shared_cache_tests.cpp`, `lua_json_tests.cpp` (new) compare both ways of
  making the vertices byte for byte, loads that run side by side, and what the decoder makes of a text.
- The patch includes the corresponding native tests. Build and install all four native files and
  both records together. An older module expects the previous in-memory vertex layout.

## Changes made here on 2026-12-24

`alive-20261224.patch` applies after `performance-20261223.patch` and gives the current `mmdhl/` sources. What Lua can call
of it stands in [LIFE.md](LIFE.md). Build and install all four native files and both records together.

- **An expression uploads what it moves** (ADR 0536). `native/skin_stream.*`, `model.cpp`, `runtime.hpp`, `renderer.cpp`: the
  blocks an expression moves carry the change in pages, a draw's runs end at page boundaries, and one range is written for each
  draw. `Instance::updateFace` evaluates the skeleton only when a bone expression changed.
- **A character with bullet holes stays on the fast path** (ADR 0536). `native/renderer.cpp`, `skin_stream.*`: the intact
  triangles of a torn part stay a streamed draw, up to three small ones follow it. `Instance::readVertices` makes a copy for whoever
  reads the vertices (`damage.*`).
- **Life** (ADR 0537). `native/life.hpp` and `life.cpp` (new): breath, gaze, blinks, feelings, lips, hands, starts and flinches, a hand
  on a wound, on the frame's workers; `life_face.cpp` (new) measures a face on its mesh, on the thread that loads it
  (`assets.cpp`, `prepareAsset`); `life_anatomy.cpp` (new) finds the fingers and the part of the body that breathes. The turns go onto the
  pose in `physics.cpp` (`submitPresentationPose`), the weights are joined in `model.cpp` (`livedMorphs`), the chest swells in the bone
  matrices (`makePalette`). `module.cpp`: the calls, one error ends one layer. The hit lean's numbers are those of EEER, the same
  author's add-on.
- **A breath one can see** (ADR 0566). `life.cpp`: the first build lifted a shoulder by three millimetres at ease, and the back that
  opened took the chest back by as much as the ribs brought it forward: nobody saw it. Now by a centimetre, measured from the
  length of each model's collarbone; the breath travels from the belly to the head; no stroke begins with a jerk, so no hair
  trembles. `life_anatomy.cpp`: ribs, belly, collarbones, upper arms and what hangs on them. Setting `breath` in percent.
  Hair and ribbons that lie before the chest go along with it (`InstanceLife::drape`), or it would come through them.
- **Nobody is a doll** (ADR 0566). The dead and who has fainted: jaw and lids by gravity, a face that a push leaves a little other
  than it was, eyes that swing and come back, a chest that a foot presses, fingers and lids that a nerve moves once more; then
  rest, at no cost. A breath that fades, one that is held, the last gulp; `LifeMouth`. When something else takes her body, how she
  stood and carried herself goes in a quarter of a second, not in one picture.
- **Wet characters.** `native/wet.*` (new) with `rtx_wet_api.h`, the renderer's interface (MIT): a state of the renderer's for each kind of part of a
  character that has been in water, given with its draws. Nothing without that renderer. `WetSettings`: off, strength, seconds.
  With the second version of that interface wet is where water was (ADR 0566): twelve places on her bones, each with an amount for
  skin, cloth and hair, a stretch and a side; `WetTouch` for splashes, drips and rain; fewer places for whoever is far off.
- `tests/life_tests.cpp`, `wet_tests.cpp`, `face_fixture.hpp` (new): a face of known measures made in memory, thousands of random facts at any
  pace, a renderer that only writes down. `tests/life_film.cpp` (new) draws the layer without the game, for whoever tunes it, and surveys
  a library. `tests/skin_stream_tests.cpp`: a ring of three buffers written in parts equals whole ones.

## Changes made here on 2026-12-25

Apply `alive-20261225.patch` after `alive-20261224.patch`. It changes the life layer, its measurements and tests.
The client module adds `LifePose` to read final facial weights before PMX group expansion. The body keeps more of
its motion in the ribs, checks the combined mouth shape and limits the rotation that a shoulder passes down the arm.
An impact has time to settle and a hand with no other controller can flex selected fingers. Rebuild both modules,
the runtime and the worker together, then regenerate their two hash records. See [LIFE.md](LIFE.md) and
[ADR 0586](../../../docs/decisions/0586-live-face-snapshots.md).

## Alive 6 on 25 December 2026

Apply `alive6-20261225.patch` after `alive-20261225.patch`. The new client uses measured lip pairs when
present and sends stroke durations to the sound layer. The body holds a single passive impact and the
face follows the chest through loss of awareness and recovery. The same patch adds tests for restricted
morphs, breathing, distance, release timing and a floor supporting the jaw. Rebuild the same four files
and regenerate both policy records. The first four returns of `LifeBreath` and the snapshot API are unchanged.

## Expressions and handoffs on 27 December 2026

Apply `alive-recovery-20261227.patch` after `alive6-20261225.patch`.
The [Life API](LIFE.md) now offers version 6 face controls, optional per-character choices and a detailed
snapshot for local diagnostics. The native layer measures additional eyelid and mouth shapes once during
asset preparation. Hit sequences and mouth envelopes use elapsed time, including at a distance.
The renderer and physics backends retain their existing input paths.

In `native/assets.cpp` a texture that another worker has just published is opened through the cache’s
existing reader. The header and size come from one handle. This keeps the streamed package build and
avoids declaring a valid but briefly busy file damaged. `tests/shared_cache_tests.cpp` exercises
concurrent loads, a held VTF and the refusal of a genuinely short VTF.

Rebuild the two modules, shared runtime and worker together. Use their own `native_manifest.py` to
regenerate both policy records. Run the `life` and `skin_stream` tests with the built runtime on PATH.

## Live shader families on 2026-12-27

Apply `source-shaders-20261227.patch` after `alive-recovery-20261227.patch`. The Windows client
checks both resident shader libraries when the engine guard reports the live family. A change
resets cached vertex buffers and shader decisions while preserving the character instance.
The Lua side invalidates material pass names. Other installations use the previous detection.

## Source impact masks on 2026-12-28

Apply `source-impact-masks.patch` after `source-shaders-20261227.patch`. In a Source view,
the hotloader requests posed vertices while an instance has masked parts. Its regular hardware
palette draws entire parts and cannot represent the cut and lining passes. Keep the split
to the affected instance and separate a batch when it contains a damaged part. The next
pose after clearing damage can use hardware skinning again. The RTX stream stays unchanged.

## Source impact indices on 2026-12-28

Apply `source-impact-indices.patch` after `source-impact-masks.patch`. A whole-model
index batch still covered the hole with a second copy of the intact fabric. The
intact, damaged and lining draws now each use the existing per-part index filter
and a distinct cache entry. The ordinary Source and RTX batches keep their fast paths.

## A change of renderer on 2026-12-28

`renderer-change-20261228.patch` applies after `source-impact-indices.patch` and gives the current `mmdhl/` sources. It
holds what follows from a change between RTX Remix and Source's shaders in a running game, and what that may cost a game
that never changes (nothing):

- `mesh_topology.hpp`, `renderer.cpp`: what the flashlight's owners leave of an index list (`KeptRanges`) is known by the
  list's number, no longer by its address. Every hole gives a torn part new lists, and one can lie in memory where one that
  went had been. Source then drew that part with the other list's ranges: a patch of triangles was missing and some of two
  that lie on each other were drawn twice, until the next hole or until the owners changed. The ranges of a torn part's old
  lists now go with the lists.
- `compatibility.cpp`: a map start reads and hashes only the library whose shaders draw (`shaderLibrary`), as before the
  live switch; the other one is 1 MB more at each start. The engine guard's function is kept once it has answered (4 ns a
  frame), not looked up again in every frame (2.6 us); without an engine guard that has the switch it is looked for every
  64th frame. Both of its copies are asked. Without the menu's (`gmsv_`) the client's own (`gmcl_`) has the choice, and with
  no answer the natives go by the loaded libraries: both are there, which means Source.
- `renderer.cpp`, `model.cpp` (`Instance::changeRenderer`), `module.cpp`: back under RTX Remix a character streams in the
  first frame, not after 120. What only Source's shaders draw from goes: a model's layout and plan for hardware skinning
  (9.0 MB for 99,476 vertices), a character's rest data (1.9 MB), expression buffers and spare snapshot. With four such
  characters the process was 38 MB smaller after the return. A preview that poses from the layout keeps it
  (`Model::dropHardwareLayout`). A shot in Source no longer passes through the triangles that RTX Remix's alpha test had
  left out at the texture coordinates it last drew.
- `model.cpp` (`Instance::publish`): a character with holes is posed once a frame in Source. Its draws ask for every
  vertex, so the pose for hardware skinning that came first was thrown away each time.
- `tests/`: `light_overlap_tests.cpp` (a new list where an old one lay, 400 holes one after the other),
  `skin_stream_tests.cpp` (three visits to Source, compared with characters that never knew the other renderer, vertex by
  vertex; what is freed, and what a preview keeps), `damage_tests.cpp` (one pose a frame with holes, and a shot after a
  change), `installation_tests.cpp` with `guard_fixture.cpp`, which stands in for the engine guard's copies (new targets
  `mmdhl_guard_fixture_gmsv` and `_gmcl`, new tests `shaders_in_use_gmsv` and `_gmcl`). `renderer.cpp` and `module.cpp`
  are in the game's client module only, so no native test has the calls between these parts:
  [test_hotloader_damage.py](../../../tools/tests/test_hotloader_damage.py) looks for them in the sources, and in the game
  `RenderStats` shows them. Right after a return to RTX Remix `streams.instances` is the number of characters drawn.

## Character expressions on 2026-12-31

`character-expression.patch` follows `renderer-change-20261228.patch`.
`mmdhl/native/life.cpp` and `life.hpp` choose a fitted expression from recent hits,
carry the visible pose through an interruption and use the remaining mouth shapes
on a sparse rig. Since 2027-01-01 the next look comes in from the lids, smile and
jaw worn when its hit began, so the 0.14 seconds are the same at every frame rate.
Lids stay as far shut at a reduced strength and through two hits in one frame.
[The Life interface](LIFE.md) describes the fallback and the
estimate of space under the chin. `mmdhl/tests/life_tests.cpp` measures the
moving vertices of generated mouths, changes style on a held face, also at 30 and
240 frames a second, and advances its clock across missed frames.

## Build

```powershell
python scripts/bootstrap.py               # the locked dependencies (each commit fetched with git; CoACD's wheel)
python scripts/patch-bullet-threading.py  # the add-on's documented Bullet patches
cmake -S . -B build -G "Visual Studio 17 2022" -A x64
cmake --build build --config Release --target mmdhl_client mmdhl_server mmdhl_worker
python scripts/native_manifest.py --bin build/bin/Release --output <a copy of native_policy.lua>
```

`tools/ci/build_hotloader.ps1` runs exactly this. The build identity is `<12 digits of git HEAD>-<UTC
configure time>`: in this repository, HEAD is the commit of this repository being built.
