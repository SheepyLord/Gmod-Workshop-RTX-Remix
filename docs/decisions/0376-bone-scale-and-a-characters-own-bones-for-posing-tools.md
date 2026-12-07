# 0376. Bone scale and a character's own bones for posing tools

- Status: Accepted 2026-12-07, the user's choice "Part 1 and option A" of the
  [design](../handover/issue29-bone-tools-design.md), with their note of the same day while it was built ("when
  scaling / moving / rotating a bone, all child bone should inherit the given transition correctly"), for what GitHub
  issue 29 ("Hotloader Model lacks exposed methods
  to perform bone manipulation", the user's own issue) still lacked after the QoL round of the same day (ADR 0375:
  the bone tools' overlays under RTX).
- Changes [ADR 0286](0286-a-carriers-current-bone-palette-in-one-native-call.md)'s capture: it keeps each bone's
  column lengths beside the rotation and position it already read, and a bone scaled to nothing no longer fails.

## Context

Measured by the QoL round in the PoC with the imported character: Ragdoll Mover and Edit Bones select the character's
carrier ragdoll, and a rotation of a carrier bone reaches the character's mesh exactly. Two things did not:

- **A bone's scale.** `ManipulateBoneScale`, where Edit Bones' scale handles and Ragdoll Mover's scale mode end
  (`rgmDoScale` in its tool), left the character as it was. The presentation read each carrier bone's matrix with its
  columns normalised (`presentationTransform`); everything after it is rotation and position. Reading the code also
  showed a fault: a scale of 0 (the usual way to hide a part) made that read throw, the capture fell back to the Lua
  matrices, which threw again in `SubmitPresentationMatrixBatch`, and every character after that one in the frame's
  batch stopped updating while the scale stayed 0.
- **The character's own bones.** Source's bone tools pose an entity's model bones through engine functions
  (`FollowBone`, `ManipulateBone*`, `BoneHasFlag`, the engine's bone setup). The carrier's model has the 58 ValveBiped
  bones; a character's hair, clothing and accessory bones (typically 100 to 400) exist only in each client's natives,
  moved by MMD physics that each client simulates, and the server has no pose for them. The natives already took a
  local pose for any PMX bone (`mmdhl.SetManualBonePose`, networked in `MMDHLManual<i>`, kept in saves and dupes),
  but nothing sent one, it had no scale, the physics overwrote it on hair and clothing, and a cleared pose stayed on
  the clients.

The design's other options were rejected: the scale in the bone poses themselves (physics bodies cannot scale, so a
doubled head would keep normal-size hair and colliders); only the bone's own vertices (an MMD character's eyes and
hair are bones of their own and would sink into a doubled head); extra bone numbers on the carrier through Lua
adapters (every add-on that loops over `GetBoneCount()` would pass the engine bones the model does not have); more
bones in the carrier model (at most 70 under Source's 128, every carrier, content pack, the animation player's builds
and saves changed).

## Decision

**1. A carrier bone's scale reaches the part it carries** (the natives):

- Both capture paths read a bone as `presentationBone`: rotation and position exactly as before, and the length of
  each column. A column of length 0 takes its direction from the other two; two or three gone keep the parent's
  rotation as at rest (else the bone's last one); a mirrored basis reads as its rotation with the magnitudes. A matrix
  that is not finite is still refused.
- **Every bone below a scaled bone inherits its scale**, as it inherits its turns and moves. Source scales only the
  bone itself: a doubled head left the carrier's own eye bones (`Eye_L`, `Eye_R`, children of the head) at their size
  and place, so the irises sat small inside the bigger head (seen in the PoC). The scales are therefore gathered down
  the carrier's own bones (a spine scales the neck, head and eyes above it, an upper arm the forearm, hand and
  fingers), each a scale about its bone after the scales of the bones above it. Each PMX bone a carrier bone drives
  takes that bone's gathered scale; a PMX bone nothing drives takes the one of the bone it hangs from (the leg's D
  bones are aliases, so driven); the bones nothing drives above the pelvis ride with the pelvis, as their pose does.
- The scale is about the carrier bone's origin along its axes and is folded into the skinning palette after the rigid
  pose (`Instance::bonePostTransforms`), so Source's hardware skinning, the CPU AVX2 path, the GPU path's CPU
  triangles and the bounds take it; SDEF, QDEF and the path without AVX2 blend the same scales by their weights. The
  hair and clothing physics keep running at the character's real size and are drawn scaled with their part.
- With no scale anywhere the palette is byte for byte as before. `GetAlignmentProbe` reports each bone's scale,
  checks vertices with it and lists the scaled and pinned bones.

**2. A character's own bones get a pose window and an API** (`mmdhl/bone_pose.lua`):

- **Pose bones…** in the context menu, beside Edit Bones, for a character with bones besides the carrier's: the PMX
  bones the carrier does not drive as a tree under the driven bones they hang from (locked), without MMD's control
  bones (全ての親, センター and the like: driven bones hang below them, which their pose could not move), named by their
  English name beside the original, a filter, three turns (degrees about X, Y, Z), three moves (PMX units), a scale (one for
  every axis or one each), Reset bone, Reset with bones below and Reset all. The chosen bone's axes and its link to
  its parent are drawn after the HUD, as ADR 0375 draws the bone tools' overlays.
- The window's slider changes go to the server at most 20 times a second (`mmdhl_action` `bone` and `bone_reset`);
  the server asks Edit Bones' permission (`CanProperty bonemanipulate` through `mmdhl.CanEdit`) and takes at most 30
  messages a second from each player.
- A pose has a scale (0 to 100 on each axis): along the bone's posed axes about its posed origin, for its own part,
  inside the scale of the part it hangs from (the same palette step as 1).
- A pose's turn and move reach the PMX bones below it, as before (the pose is the bone's local transform), and its
  scale too (the same palette step as 1), up to the next bone the carrier drives.
- **Pins.** The bones below a posed bone that the hair and clothing physics move follow its pose as children instead of
  swinging (the user's note): their bodies become followers of the pose (`Instance::pinned`, the hair and clothing
  world rebuilt by its existing reset when the set changes); a posed bone the physics moves is held too, with the
  dynamic bones above it up to the first one that is not. A pose at rest gives them back.
- A pose at rest clears the bone, and the clients put a cleared bone back at rest; each client applies only the bones
  whose pose changed.
- The API, for other add-ons too: `mmdhl.GetPoseBones(ent)`, `mmdhl.GetManualBonePose(ent, index)`, (server)
  `mmdhl.SetManualBonePose(ent, index, pose)` and `mmdhl.ResetManualBonePoses(ent[, list])`, (client)
  `mmdhl.GetPoseBoneMatrix(ent, index)`, and the server hook `MMDHL.ManualBonePose(ent, index, pose)`. `AssetInfo`'s
  bone list gives each bone's rigid body (0 none, 1 follows the bone, 2 moved by the physics).

## Consequences

- Edit Bones' and Ragdoll Mover's scale modes work on imported characters, and a scaled bone carries everything below
  it; a part scaled to 0 is hidden and no other character stops. Mirroring is not carried. Long hair under a doubled
  head hangs twice as long (the physics is not scaled).
- Unlike on a Source model, the bones below a scaled carrier bone are drawn where the inherited scale puts them while
  the carrier's own bones stay where Source keeps them: the bone tools' handles for those bones (Ragdoll Mover's gizmo,
  Edit Bones' dots) sit at the unscaled places. Ragdoll Mover's own "scale children" also scales the children, so with
  it on they are scaled twice.
- Source's bone tools still see only the carrier's bones; the character's own bones are posed in the Hotloader's
  window or by an add-on through the API. The window's in-world axes are drawn, not dragged.
- A change of the pinned bones rebuilds that character's hair and clothing world, as Reset physics does: the
  simulated bones start again from the pose.
- The natives' release stays 2.3.1 with a new build; the Lua checks the four natives by their hashes as before.
- Tests: `source/mmdhl/tests/bone_scale_tests.cpp` and `pinned_bone_tests.cpp` (the native part's C++ tests), the
  changed collapsed-column check in `native_tests.cpp`, `tools/tests/test_hotloader_bone_pose.py`, and PoC runs
  ([report](../handover/issue29-bone-tools-report.md)).
