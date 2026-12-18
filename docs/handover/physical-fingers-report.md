# Physical fingers, P1: report (2026-12-17)

P1 of [the plan](physical-fingers-plan.md) the user approved on 2026-12-17 ("Approve as written"), built on their
"Start P1 here" in the planning session: physical fingers for Model Hotloader ragdolls, part of the Dynamic Ragdoll
Collision Joint. [ADR 0419](../decisions/0419-physical-fingers-for-hotloader-ragdolls.md) records the decision.
**Off by default and not announced**: no changelog line, README or Workshop text until the user's verdict in their game
(the plan's "Off, own switch, verdict first"). Built on the branch `claude/physical-fingers-plan-ae98ae`, merged into
`main` on 2026-12-17 at the user's word and shipped off in the package. P2 (the toes) has not started.

## What the player gets

- **Physical fingers** in the library's Physics & Performance tab, Dynamic Ragdoll Collision Joint sub-tab (and the
  Utilities Characters page): **Use physical fingers**, the host's switch (`mmdhl_realistic_ragdoll_physical_fingers`,
  0), acting only while the joints are on; then each player's own **Fingers on your screen** (Physical, or Relaxed only:
  the relaxed fingers of ADR 0295 without contact), **Physical fingers within** (400 units, about 10 m), **Ragdolls with
  physical fingers** (4) and **Show hand shapes**. Texts in the seven languages.
- The fingers of the nearest ragdolls swing with the hand's motion, lag and settle, curl as the wrist extends and open
  as it flexes, sag under the server's gravity, and rest on what is drawn near them: the map, props and other entities,
  other Model Hotloader characters and the ragdoll's own body. Hair and clothing the physics moves are passed through
  (the user's choice), and nothing is pushed.
- A ragdoll spawned while the switch is on has a palm-sized hand body (the fitter's `palmHands`), so the hand rests on
  its palm and the fingers do the rest. Where the drawn palm still sinks into what it lies on, the drawn hand is lifted
  out by up to 3 cm, eased.
- A hand the Finger Poser or Edit Bones posed is held at its pose, and contact still stops it. The Dynamic Active
  Ragdoll's grip, fist and other tense states are held there too, and its relaxed and limp hands are passive.
- Farther ragdolls keep the relaxed fingers.

## How it works

- **Natives** (`packages/model-hotloader/source/mmdhl/native/hands/`, the patch `physical-fingers.patch`,
  `source/Source.md`): the hand model from the carrier rig and the mesh (15 segments, axes, capsules from each segment's
  own vertices, a palm box), an XPBD solver (at least 240 substeps a second, joints, limits, contacts; the passive
  moments and gravity implicit at each joint), the surfaces near each hand (characters' drawn triangles in pieces of at
  most 96 per bone, the map read from its BSP on a worker into a triangle tree, the entities Lua reports), the palm's
  lift, and an override in `evaluatePose` that draws the finger bones where the solver has them. The client bindings
  (`SetHands`, `GetHandsInfo`, `SetHandsProps`, `HandsSetMesh`, `HandsLoadMap` and the rest) and the step in
  `PrepareFrame`. Native tests: `hands_solver` (11 cases), `hands_map` (3,754 checks, Release, Debug and
  AddressSanitizer builds, by the subagent that wrote the map reader), `hands_model`.
- **Lua** (`mmd_hotloader/lua/mmdhl/hands.lua`, [its page](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/hands.lua.md)):
  the switch and settings, choosing the nearest ragdolls every 0.25 s, the entities near each hand every frame, a
  model's meshes once each, the map once a map, the view. `anatomy.lua` gives a ragdoll's fingers to `hands.lua` while
  it holds them; `server.lua` asks `hands.lua` for the spawn option; the render guard's list names the new file.

## Departures from the plan

Recorded in ADR 0419: meshes of entities through `util.GetModelMeshes` only (no engine model cache); the hands step in
the natives' parallel frame preparation rather than across frames; the thumb meets the other fingers but neighbouring
fingers do not meet each other (their capsules overlap at most rigs' bind pose and the contact kept hands awake); the
thumb's base turns on perpendicular axes; Show hand shapes is drawn over the simulated ragdolls in the world, not on the
model's page; a ragdoll that moves from the far tier to the near one changes at once, not eased.

## Tests

- **C++** (the natives' CTest, Release, in a build of the stage): every test passes but `character_import_worker`,
  which always fails in this source copy (its script is not in the repository; known before this round). The solver's
  cases: rest, the game's gravity with uneven frames palm down and up (rests and sleeps within 0.85 s; palm down curls
  further, 450 against 432 degrees summed), tenodesis, a hanging hand, passivity (energy never rises), damping, a floor
  (pads at most 2 mm in), a hand beginning deep in the floor, a held pose against gravity, inertia, a hard shake.
- **Lua** (LuaJIT): [`test_hotloader_hands.py`](../../tools/tests/test_hotloader_hands.py.md), seven scenarios (off is
  off; the nearest ragdolls; the Active Ragdoll's states; a refused ragdoll and a changed instance; meshes; what a hand
  may rest on; the spawn option), and `test_hotloader_anatomy.py`'s new `fingers_physical`; the 36 earlier anatomy
  scenarios pass.

## The PoC runs

gm_construct, RTX on, 1920x1080, the Model Hotloader's own character as ragdolls, a scratch QA add-on and probe
(the worktree's `out/pf`, untracked) under `out\r10\poc.lock`. Each hand's state came from `GetHandsInfo` every frame.

**Run 1** found three problems:

- **Cost.** A hand lying against the character's own hip had 17,000-23,000 of its triangles in a 54 cm box round the
  wrist, and the candidate box grew with the frame time; the hand cost 300-750 ms a step and the game ran at 2.7
  frames a second (75.7 off).
- **The fingers never rested** under the game's gravity: gravity as each segment's velocity fought the joint-by-joint
  passive moments, 0.47 degrees a frame (reproduced offline, and gone with gravity as each joint's moment).
- **The test moved nothing:** frozen bodies set in place on the server do not reach the client.

**Run 2** (gravity through the joints, pieces of each bone's triangles, a box round the fingers, capped growth and
substeps; the QA moving bodies by velocity): one ragdoll's hand cost 0.05 ms a step; in a pile of five ragdolls a hand
buried in another character cost 1.3-2.0 ms (20-50 at worst) and the game ran at 30.6 frames a second against 84.5.
The fingers swung and settled as described in RESEARCH.md ("Physical fingers P1 in the PoC"). No hand slept: the box
followed the fingers, so the surfaces it held changed with every small motion.

**Run 3** (a box fixed to the hand on a 1 cm grid, the nearest 64 candidates a segment, the lift's points tested near
the palm only, a stillness measured from where it began): a whole hand step (gathering, the lift and the solver) cost
0.15-0.18 ms on one ragdoll and 2.4-3.8 ms in the pile; still no hand slept. The record showed why: the thumb alone
swung about 2 degrees every frame while the four fingers held to 0.1. The palm box pushed a thumb segment lying beside
it out of whichever face was nearest, which changed from one frame to the next.

**Run 4** (the palm box only for segments clear of it at the bind pose and only out of its palm's side; a finger change
under 0.05 degrees not drawn; the hands' work a frame counted, `HandsFrameStats`): the thumb steady. The work a frame:
0.3 ms of hand steps and 0.05-0.07 ms of evaluating the pose again for one ragdoll; in the pile 14 ms of hand steps (on
the workers) and 0.33 ms of evaluation, so the pose evaluation is not the cost. The pile's hands slept in 176 of 2,064
recorded hand frames. The hand over its own body, lowered 7 degrees at a time: from the fourth height its fingers lay
on the thigh, 3-4 of them touching it (the screenshot shows the hand on the thigh, the touching capsules red).

**Run 5** (gathering skipped while the hand and what is near it are unchanged; each segment searches only the
triangles near the fingers): the pile of five ran at 61.6 frames a second against 82.0 with the fingers off (median
15.8 against 11.8 ms; 30.1 in run 3 and 33.3 in run 4), its hands' steps 10.8-15.0 ms of worker time a frame for four
ragdolls; one ragdoll 0.3 ms of hand steps and 0.05 ms of evaluation a frame. The resting pile's hands slept; a lone
resting ragdoll's did not: its thumb still trembled below a tenth of a degree a frame, never counted as slow.

**Run 6** (a hand settled once no joint's angle moved more than 0.06 degrees in a frame): lone hands slept, 66-151
recorded frames a scene (none before), one ragdoll's hand steps 0.3 ms a frame. The pile fell differently: five bodies
tangled (41 contacts with other characters, 18 with their own at most), its hands never slept, 17-21 ms of hand steps
a frame on the workers, and the game ran at 44.3 frames a second against 88.7 with the fingers off. A tangled pile still
halves the frame rate; run 5's pile, less tangled, cost a quarter.

In every run each player's settings held: nothing hooked with the switch off (`hooks=0`), three hooks on, and off
again at the end. No Lua error in any run.

## Limits

- **Dense piles.** A hand buried in other characters gathers thousands of their triangles each frame while they move
  or their hair does; four tangled ragdolls cost about half the frame rate (run 6). Next steps if the user wants it
  cheaper: each character's drawn vertices skinned once a frame for every hand near it (now once a triangle a hand), a
  grid over a hand's triangles for the segments' search, fewer ragdolls by default (the count is each player's), or
  leaving out a hand that lies deep inside another mesh.
- **Sleep** needs the hand and everything near it still: a ragdoll the physics still nudges, or characters whose hair
  moves, keep their neighbours' hands awake.

## What was not tested

- The user's own characters, servers and other players (multiplayer), the Finger Poser and Edit Bones on a simulated
  hand, the Dynamic Active Ragdoll's hand states with the engine running, `util.GetModelMeshes` under RTX with many
  props near hands, a map change with hands active, very high-poly characters beyond the one in the PoC.
- The far tier's change to the near one is not eased; a fast-moving ragdoll can take its fingers through thin surfaces
  between frames (no continuous collision beyond the substeps).

## Files

- `packages/model-hotloader/source/mmdhl/` (26 files, `physical-fingers.patch`, `Source.md`), the four natives,
  `bin/mmdhl-native-release.json` and `native_policy.lua`, rebuilt as ADR 0107 describes.
- `packages/model-hotloader/mmd_hotloader/lua/mmdhl/hands.lua` (new, with its page), `anatomy.lua`, `anatomy_ui.lua`,
  `server.lua`, `lua/autorun/mmdhl.lua`, the seven `mmdhl.properties`, the pages of `anatomy.lua` and `anatomy_ui.lua`.
- `companion/nativeloader/lua/autorun/_nativeloader_guard.lua` (the bundled list).
- `tools/tests/hotloader_hands_harness.lua`, `tools/tests/test_hotloader_hands.py` (new, with their pages),
  `tools/tests/hotloader_anatomy_harness.lua`, `tools/tests/test_hotloader_anatomy.py` and their pages.
- `docs/decisions/0419-physical-fingers-for-hotloader-ragdolls.md`, `docs/RESEARCH.md`, this report.

## What is left

- The user's verdict in their game; then the changelog line, and P2 (the toes) on their word.
- The cost in dense piles (Limits), if the user finds it too high.
- Merging: the coordinating session's. Merged into `main` on 2026-12-17 at the user's word; first numbered 0418, renumbered 0419 at the merge (0418 went to
  the RTX joiners' client Lua size limit, merged first).
