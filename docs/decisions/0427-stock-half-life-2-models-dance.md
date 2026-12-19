# 0427. Stock Half-Life 2 models dance in the Advanced MMD Animation Player

- **Status** Accepted 2026-12-19, from the user's request while the animation player was brought to its own Workshop
  item (Workshop 3718373357, the standalone add-on): "Please make stock hl2 models also works". Built and tested on
  the standalone add-on first, then brought to the RTX package's copy so both behave alike.
- **Scope** The Character Motion Importer's Lua only (`packages/character-motion-importer`): `sh_core.lua`'s reference
  pose lookup and `cl_menu.lua`'s build copy and arm correction, and a test. No loader, runtime or native module
  changes.
- **Number** 0427: `main` ends at 0426; 0400-0415 are the unmerged character kits branch's.

## Context

The player builds a dance for a model against the model's **reference pose**: a VMD motion's rotations are deltas on
the standard ValveBiped A-pose (upper arms 37.42 degrees below horizontal), and the build measures the model's rest
pose in its Reference sequence, corrects the upper arms' inclination to the standard one (`arm_reference_corrections`)
and plays the result on that sequence. Stock Half-Life 2 models were refused, in two ways, measured in the public build
(27128702) with the add-on's own probes, server and client:

| Models | Reference | Arms in it, from straight down | What the add-on said |
|---|---|---|---|
| Citizens (`models/humans/group01..03/*`), Odessa | `reference` | 10.5-13.3 degrees | "uses a Reference pose with right-arm angle 10.6 degrees, so Referencef is required but was not found" |
| Alyx, Barney, Kleiner, Eli, Mossman, Breen, the Monk, the G-Man, Metrocops, Combine soldiers | none | | "has no Reference sequence. This model is not supported yet." |
| Player models (`models/player/*`) | `reference` | 40.3-44.7 degrees | supported already |

- **A `ragdoll` sequence on every one of them.** It is the sequence the game makes a ragdoll in (`ACT_DIERAGDOLL`,
  sequence 0 on nearly all), the model's bind pose: on a citizen it differs from `reference` by at most 0.044 degrees
  on any bone and 0 units (server, `npc_citizen`). Its arms are 33.6 degrees from down on Alyx and Mossman and 40.3 on
  the others.
- **An `idlenoise` that is not a basis.** The add-on reads an `Idlenoise` sequence as a pose turned a quarter (+Y front,
  +X left) for models without a Reference, since its first release. Alyx, Barney and the citizens have one, and so had
  it taken for their pose; Kleiner and the citizens also have `idle_noise`. Theirs is a delta layer added on top of
  another sequence: flags 13588 in `GetSequenceInfo`, `STUDIO_DELTA` (0x4) and `STUDIO_POST` (0x10) among them, where
  `ragdoll` has 12288.
- **The arms of a citizen hang nearly straight down.** The build's arm correction kept each arm's sweep (its direction
  in the horizontal plane) and re-inclined it; a citizen's arm, 10-13 degrees from vertical, points anywhere from 100
  to 139 degrees off forward, so its sweep says little. The player models' reference sweep is 94.17 degrees.
- **A new client-side copy keeps the pose of its first bone set-up.** The build poses a hidden `ClientsideModel`.
  Made and set up at once, as `build_dummy_for_model` did, a citizen's copy showed its bind pose (arms 40.29 degrees
  from vertical) though its sequence was `reference`, in that frame and a frame later; a copy posed before its first
  set-up showed the Reference (10.45), and a copy set up at creation still showed the bind pose when posed again a
  frame later. So a citizen's build measured the bind pose and corrected its arms by 12.3 degrees instead of about 42.
  For models whose reference is their bind pose (the player models, MMD ports, the HL2 NPCs' `ragdoll`) the two are
  the same and nothing showed.
- **Not this decision's: the slow builds.** A citizen's and a Metrocop's build take the legacy path from the first
  frame, about 50 s and 38 s for the add-on's sample dance where the others take 5: the fast path declines their
  skeleton when it compiles (a tracked bone without a bone matrix on the hidden copy), as it does for any such model.

## Decision

1. **A model with neither Reference nor an Idlenoise basis builds and plays from its `ragdoll` sequence.** The
   required lookup (`LookupRequiredReferenceSequenceInfo`, the gate of selecting, building and playing) takes
   `ragdoll` when there is no `Reference`, and the posing lookup (`LookupReferenceSequenceInfo`) has `ragdoll` between
   Idlenoise and the idle fallbacks, so both name the same sequence. The info is marked `stockReference`.
2. **An Idlenoise is a basis only when it is not a delta sequence**, read from `GetSequenceInfo(seq).flags`, never by
   posing the model (a client copy keeps its first set-up's pose). A model whose Idlenoise is a full pose keeps its
   turned basis for posing and is refused for a build without a Reference, as before.
3. **A Reference with the arms nearly straight down no longer needs a Referencef.** The Referencef still comes first
   when the model has one; without it the Reference is used and marked `armsDown`, and the build's arm correction
   raises the arms, as it does for every other arm pose. An arm within 20 degrees of vertical is raised along the
   player reference's sweep, 94.17 degrees from forward to its side, instead of its own.
4. **A new build copy is posed in its reference before its first bone set-up** (`build_dummy_for_model` calls
   `force_reference_pose` for a fresh copy instead of a bare set-up).

## Consequences

- In the public build every stock character the player tried builds and dances: a citizen, Alyx, Barney, Kleiner, a
  Metrocop and a Combine soldier, on the spot and side by side, with no Lua error; the citizen's arms are raised by
  44 degrees, Alyx's by 19 and the others' by 12.3.
- A port with a standard Reference, with a Referencef, or with an Idlenoise basis builds as before (the harness's
  `mmd_port`, `referencef` and `idlenoise_basis`). A port whose Reference holds the arms down and that ships no
  Referencef was refused and now builds with its arms raised.
- Built animations keep their names: a stock model's builds are new files; nothing built before changes.
- `tools/tests/test_motion_reference.py` runs the lookup under LuaJIT with made-up models of each kind
  ([motion_reference_harness.lua](../../tools/tests/motion_reference_harness.lua.md)).
- The standalone add-on (Workshop 3718373357, `SheepyLord/Gmod-Mmd-Motion-Importer`) carries the same change.
