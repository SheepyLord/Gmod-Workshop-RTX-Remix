# GitHub issue 29's remainder: bone scale and the character's own bones (design, 2026-12-07)

Issue 29 ("Hotloader Model lacks exposed methods to perform bone manipulation"): posing tools such as Ragdoll
Mover could not "confidently attach" to Model Hotloader characters. The QoL round of 2026-12-07
([report](qol-issues-26-32-report.md), [ADR 0375](../decisions/0375-tool-overlays-drawn-over-the-path-traced-picture.md)) fixed the tools' overlays under RTX and
measured that Ragdoll Mover and Edit Bones select the character's carrier ragdoll and that rotations of its 58
ValveBiped bones reach the character exactly. Two gaps were left. This is the design for them, for the user to
approve before anything is built. Edited on this session's branch from `origin/main` `23b8b4d8`; gated in
`out/worktrees/i29`.

## What the code shows

- **Scale is dropped in one place.** `presentationTransform` (`source/mmdhl/native/presentation_matrix.hpp`)
  normalizes each captured bone matrix's columns, for the one-call capture (`CapturePresentationBones`, ADR 0286) and
  for the Lua matrix path alike. Everything after it is rotation and translation (`btTransform`).
- **The skinning palette can carry it.** `Instance::publish` (`model.cpp`) builds one 3x4 matrix per PMX bone, "rest
  MMD space to Source world". Source's hardware skinning (`renderer.cpp`, `LoadBoneMatrix`), the CPU AVX2 path, the
  GPU path's CPU triangles and the bounds all read that palette, so a scale folded into it reaches them unchanged.
  Only SDEF and QDEF vertices (and BDEF on processors without AVX2) are skinned from the rigid transforms.
- **A zero scale breaks the whole frame (read from the code, to confirm in the PoC).** Edit Bones and Ragdoll Mover
  can set a bone's scale to 0, the usual way to hide a part. `presentationTransform` throws on a zero column, the
  capture falls back to the Lua matrices, they throw again in `SubmitPresentationMatrixBatch`, and every character
  after that one in the frame's batch stops updating while the scale stays 0. A negative scale gives that bone a
  wrong rotation (a mirrored basis read as a rotation).
- **The natives already take a pose for any PMX bone.** `mmdhl.SetManualBonePose(ent, index, {translation, rotation})`
  (server, `carrier.lua`) is networked in `MMDHLManual<i>`, kept in saves and dupes (`persistence.lua`) and applied
  on every client with `native.SetBonePose` to the bone's local pose. Bones the carrier drives ignore it (Source
  drives them), bones the hair and clothing physics drive are overwritten by the simulation, the others (accessories,
  the kinematic roots of hair chains) obey. Nothing uses it: the server's `bone` action has no sender, and it has no
  scale.
- **Why no Source bone tool can see the character's own bones.** Edit Bones, Ragdoll Mover and the rest work on an
  entity's model bones by index through engine functions (`FollowBone`, `ManipulateBone*`, `BoneHasFlag`,
  `TranslateBoneToPhysBone`, the engine's bone setup). The carrier's model has the 58 ValveBiped bones. A character's
  hair, skirt and accessory bones (typically 100 to 400) exist only in each client's natives, posed by MMD physics
  that each client simulates; the server has no pose for them.

## Part 1: bone scale reaches the character

**Recommended, S1: each carrier bone's scale applied to the part it carries.**

- The capture keeps each bone's column lengths beside its rotation and position (both paths). Rotation, position,
  the physics and the alignment stay exactly as now.
- Each PMX bone takes the scale of the carrier bone that drives it, or of its nearest driven ancestor. The leg's
  "D" bones are already aliases of the leg bones (`rig.cpp`), so they count as driven. A scaled head therefore scales
  the eyes, hair and accessories hanging from it, as a Source model's head does with its hair and eyes in one mesh;
  a scaled spine leaves the head alone, as Source leaves a bone's children. Whatever Source does to the children's
  positions comes in the carrier's own matrices, so it is followed as it is.
- The scale is applied about the carrier bone's origin along its own axes (what `ManipulateBoneScale` means) and
  folded into the skinning palette; SDEF and QDEF vertices get the same scale on the CPU.
- The hair and clothing physics keep running at the character's real size and are drawn scaled with their part: the
  head and its hair keep their relation, and long hair under a doubled head hangs twice as long.
- With no scale anywhere the palette is byte for byte what it is today.
- A zero scale hides the part, as on a Source model, without stopping anything; a negative scale is drawn as its
  magnitude (mirroring is not carried).
- `GetAlignmentProbe` reports each bone's scale and checks vertices with it, so the alignment error stays near 0.

Rejected: **S2**, the scale in the bone poses themselves: the physics bodies cannot scale, so a doubled head would
keep normal-size hair and its colliders. **S3**, only the bone's own vertices: on an MMD character the eyes and hair
are separate bones, so they would stay small and sink into a doubled head.

**Cost:** the natives only (`module.cpp` capture, `physics.cpp` presentation, `model.cpp` palette and the scalar
path, `runtime.hpp`, the probe), about 200 lines; one natives build (about 5 minutes) and import; no Lua change.
Small to medium.

## Part 2: the character's own bones

| Option | What | Cost | |
|---|---|---|---|
| **A. A pose window and a public API** | **Pose bones** in the character's context menu, beside Edit Bones: the PMX bones the carrier does not drive as a tree, named as in the library (translation with the original, ADR 0373), a filter, rotation, position and scale, Reset bone, chain and all; the chosen bone shown in the world by an axis drawn over the picture (ADR 0375's pass). Posing a hair or skirt bone **pins** it: its body follows the pose instead of the simulation and the bones below keep swinging from it; Reset gives it back to the physics. A scale per PMX bone, the same mechanism as part 1. Saved, duplicated and networked through the existing channel; Edit Bones' permission (`CanProperty bonemanipulate`) and the Hotloader's own. A documented Lua API for other add-ons: the list of pose bones, a bone's drawn world matrix (client), set, get and reset a pose (server), a hook when one changes | Large: the window and server (about 500 lines of Lua), the pinned set and the PMX scale in the natives (about 100 lines, the existing secondary rebuild), six translations, tests | **Recommended** |
| B. Edit Bones' own gizmos for these bones | GMod's widget classes subclassed for PMX bones | Widgets are hit-tested on the server, which has no hair pose, and `FollowBone` needs a real bone: swinging bones could not be clicked reliably until pinned. Large, on top of A's natives | A later step, if wanted |
| C. Extra bone numbers on the carrier | Ragdoll Mover and Edit Bones see 58 + N bones through Lua adapters, as the old `mmdhl_ragdoll` entity did | Every add-on that loops over `GetBoneCount()` and passes a number to an engine function would get a bone the model does not have; the server has no pose for them; the Hotloader's own capture checks the count | Rejected: a risk to every add-on |
| D. More bones in the carrier model | Real Source bones for the PMX bones | At most 70 more (Source's limit of 128) for 100 to 400 bones; every carrier changes, and with it content packs' carriers, the animation player's builds (ADR 0259) and saves; physics bones would still fight the tools | Rejected |
| E. The reason and the API documentation only | This section and the existing `SetManualBonePose` documented | Small | The minimum |

## The plan once approved

1. Part 1 (S1) in the natives, with a C++ test that fails without it: a presentation-driven character with a doubled
   head has its head and a hair vertex at twice their distance from the head bone, other vertices unchanged; no scale
   gives the same palette; a zero scale draws the head at its pivot without an error.
2. A PoC run with the imported character: the head scaled to 2 with Edit Bones and with Ragdoll Mover shows on the
   character; rotations still match (alignment error near 0); a zero scale hides the head and other characters keep
   moving.
3. Part 2 as the user chooses (A recommended), with its tests and a PoC run posing a hair bone and an accessory.
4. An ADR (0376, after the QoL round's 0372-0375), a CHANGELOG line, the Model Hotloader part's README and a report.

Not changed: the loader, the carrier model and its 58 bones, the physics' size. Nothing is pushed, published or
posted.
