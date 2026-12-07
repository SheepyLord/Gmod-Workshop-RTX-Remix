# GitHub issue 29's remainder: bone scale and a character's own bones (2026-12-07)

The rest of GitHub issue 29 of `SheepyLord/Gmod-Workshop-RTX-Remix` ("Hotloader Model lacks exposed methods to perform
bone manipulation"), after the QoL round of the same day ([report](qol-issues-26-32-report.md),
[ADR 0375](../decisions/0375-tool-overlays-drawn-over-the-path-traced-picture.md), on `main` as `3c34f806`). The [design](issue29-bone-tools-design.md) was approved by the user as "Part 1 and option A";
while it was built they added: "when scaling / moving / rotating a bone, all child bone should inherit the given
transition correctly". [ADR 0376](../decisions/0376-bone-scale-and-a-characters-own-bones-for-posing-tools.md).
Branch `claude/fervent-fermat-406af1` (this session's worktree; the worktree hook allows edits only there), built on
`23b8b4d8` and then moved onto `origin/main` as one commit (now on `4d128982`, the QoL round's record; the earlier
series stays on the local branch `issue29-bone-tools`), gated in `out/worktrees/i29`. On the user's "Issue 29 fixes are
accepted" the coordinating session gated `3b405ac2` again (64 of 64 CTests, 2,752 Python tests) and fast-forwarded
`main` to it; item 3829070317 took `0.0.0-dev.20261207203649+c4a2a46c`. Nothing posted on GitHub.

## Part 1: a carrier bone's scale

- `presentationBone` (`native/presentation_matrix.hpp`) reads a bone matrix as before plus each column's length; a
  collapsed bone takes its parent's rotation as at rest, a mirrored one the rotation nearest that; both capture paths
  keep the scales and hand them to `submitPresentationPose`.
- `Instance::bonePostTransforms` (`native/model.cpp`): the carrier bones' scales gathered down the carrier's own bones
  (the user's note), each PMX bone taking the gathered scale of the carrier bone that drives it or of the bone it hangs
  from, folded into the palette after the rigid pose; SDEF, QDEF and the path without AVX2 blend the same scales by
  weight. No scale: the same palette, byte for byte.
- Before the user's note the scale went to the PMX bones a carrier bone drives and the ones hanging from them, up to the
  next driven bone, as GMod scales a Source model. The PoC showed why that was wrong for these characters: a doubled
  head kept its irises small inside it, because the carrier's eye bones are children of the head and GMod scales only
  the bone itself.
- The fault found while reading the code, reproduced on the natives before the change (run 03): a scale of 0 threw in
  the capture and again in `SubmitPresentationMatrixBatch`, and the characters stopped presenting. It is read now (the
  part collapses to its bone).

## Part 2: a character's own bones

- `mmdhl/bone_pose.lua` (new): the API (`mmdhl.GetPoseBones`, `GetManualBonePose`, `SetManualBonePose`,
  `ResetManualBonePoses`, `GetPoseBoneMatrix`, hook `MMDHL.ManualBonePose`), the server's handling of the window's
  `bone` and `bone_reset` messages (Edit Bones' permission, 30 a second), the client's apply (only changed bones, a
  cleared one back at rest), the **Pose bones…** window and the chosen bone's axes after the HUD.
- The natives: a pose's scale (`SetBonePose`, `GetState`/`SetState`), the pins (`Instance::updatePins`: after the
  user's note the physics bones below a posed bone follow it, and a posed physics bone holds the ones above it; before,
  the ones below kept swinging), each bone's rigid body kind in `AssetInfo`.
- `carrier.lua`'s `SetManualBonePose` moved to the new file; `server.lua`'s carrier `bone` branch and `instances.lua`'s
  loop replaced by it; the render guard's list of bundled Lua names it; seven catalogs.
- Bone names: the design said "named as in the library (translation with the original)"; the window uses the PMX's own
  English bone name beside the original instead (no machine translation for hundreds of bones).

## What went wrong on the way

- The first per-bone body kind went into `Model::info()`'s bone list. That manifest is hashed into the asset's id
  (`importAsset`), so every new import would have had a new id; the full C++ suite caught it (`vrm_import_and_springs`,
  "the imported asset keeps its identity"). It is in the `AssetInfo` binding now; the commits before the fix carry
  natives with it and must not ship alone. Its first version there called nanoem from the module itself, which links
  nanoem statically into a module that calls it: the server module grew by 150 KB. The kinds come from the runtime's
  `boneBodyKinds` now (the server module 1,919,488 bytes, 5.6 KB over `main`'s).
- Python edits of LF source files turned them to CRLF once; put back before the final build.

## Tests

- C++ (`packages/model-hotloader/source/mmdhl/tests`, built with the natives, run on the hidden desktop): `bone_scale`
  (32 checks: reading matrices, a lower body's scale on its cloth through CPU and hardware skinning, largest vertex
  error 0.0003 Source units; a scale of 1 giving the same palette; the head under a scaled carrier bone 0.0001 units
  from the inherited scale; a manual scale inside a carrier scale) and `pinned_bones` (9 checks, reference and
  `cpu_mt_v2`: all eight hair bodies follow a pose on the fourth, the strand 0 units and 0 degrees from its pose,
  released at rest). The whole suite: 40 of 41 pass; `character_import_worker` fails as always in this source copy
  (`scripts/test-character-import.py` is not in it).
- On the natives before the change `bone_scale` does not compile (no scale input exists) and `pinned_bones` fails at
  run time: no hair body follows the pose (`0 0 0 0 0 0 0 0`).
- Lua: `tools/tests/test_hotloader_bone_pose.py` (7 tests) passes; on the add-on before the change the harness
  scenarios fail (no `bone_pose.lua`). `check_addon_i18n.py`: 0 problems. The first gate found two existing harnesses
  that load `instances.lua` and `server.lua` without the file those now hand the poses to (`hotloader_idle_frames`'s
  `pose_state`, `hotloader_server`'s `remove`): both load `bone_pose.lua` now, as the add-on does. It also found the
  decision index row without its status column.
- The gate (`tools	est.ps1 -Config Release` in `out/worktrees/i29` at `13744816`): all checks passed (2,727 Python
  tests, 15 skipped; the C++ build and CTest). The Debug configuration fails in `fs_accel`'s `test_index.cpp` static
  asserts, as it does on `main`; the gate is run in Release. Again after the move onto `main` (`95c3170c` on `3c34f806`): 2,752
  Python tests passed (15 skipped) and 63 of 64 C++ tests; `nl_loader_update_bin`'s `race` case failed once under the
  gate's parallel load ("Windows could not lock the update file") and passed 3 of 3 runs alone (the loader is
  unchanged here). On `4d128982` (`be943af4`): 2,752 Python tests passed (15 skipped) and 63 of 64 C++ tests; this
  time `nl_client_catalog_tests` failed once in the gate, a known intermittent test, and passed 3 of 3 runs alone.

## PoC

PoC install, gm_construct, RTX on, 1920x1080, two imported characters (the PoC's Linlong: 731 PMX bones, 60 driven by
the carrier, 547 moved by the physics, 124 others), drivers and probes under the session worktree's `out/i29poc`
(git-ignored). Scales set with `ManipulateBoneScale` on the carrier, where Edit Bones' scale handle and Ragdoll
Mover's `rgmDoScale` end. "Head ratio": the mean distance from the head bone of the 29,491 drawn vertices that lay
within 14 units of it at the start. Alignment: `GetAlignmentProbe`'s largest bone and vertex errors (128 vertices).

| Run | Package | Result |
|---|---|---|
| 01, 02, 04 | `0.0.0-dev.20261207i29b`/`c` (scale per driven part, strand pins up to the posed bone) | Alignment at most 0.0001 (bones) and 0.0004 (vertices) units in every state. Head ×2: ratio 1.977 to 1.978, other character 1; turned as well: same ratio, alignment unchanged; (1, 1, 1.6): 1.141; 0: 0.022, and both characters keep presenting (frames 4998 then 5052 half a second later); back to 1: 1.000. A head hair bone (`Hair_17_02`) posed 60 degrees through the window's message: pinned `193 194`; an accessory (`両目`) scaled 2; Reset all: nothing pinned or scaled |
| 03 | the QoL round's package (natives before the change) | Head ×2 and 0 show nothing on the character; at 0 both characters stop presenting (frame 4577 at both reads, half a second apart) |
| 05 | `0.0.0-dev.20261207i29d` (after the user's note: inherited scale and pose, the final natives) | Alignment as above. Head ×2: ratio 1.991 (the eyes and irises now come with it; 1.977 before); chest (`Spine2`) ×1.4: the head's vertices 1.400 times as far from the chest bone as before (mean 17.372 to 24.320 units), the head, neck and arms drawn larger; back to 1: 1.000. A strand root under the head (`Hair_17_01`) turned 70 degrees through the window's message: pinned `193 194 470 471`, the whole strand; Reset all: nothing pinned or scaled |

Shots: run 01 from behind (head ×2 with its hair, (1, 1, 1.6), head hidden at 0, the window with a hair bone), run
03 from the front (the old natives: a full-size head at scale 0), run 02's window after the layout fix. Run 04's front
view showed the doubled head with blank eyes, which led to the inherited scale above; run 05's front views show the
doubled head with its eyes and the larger chest carrying the head and arms. The probes' `renderError` reads say
nothing (the Hotloader clears that value each frame); the presented frames are the evidence that characters keep
moving.

## Not done / for the coordinating session and the user

- Replies on the GitHub issue: none posted.
- The bone tools' handles stay where Source keeps the carrier's bones: with a scaled spine, Ragdoll Mover's gizmo for
  the head sits at the unscaled head. Ragdoll Mover's own "scale children" doubles the inherited scale.
- The window's in-world axes are drawn, not dragged (design option B, not built).
