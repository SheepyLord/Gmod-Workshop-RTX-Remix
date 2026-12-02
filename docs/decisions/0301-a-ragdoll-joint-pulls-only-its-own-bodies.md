# 0301: A ragdoll joint pulls only its own bodies, and a ragdoll at rest holds still

- Status: Accepted 2026-12-01. The user's report on the build of ADR 0299 (`0.0.0-dev.20261202015459+5d5b27a2`),
  against the build before round three (`0.0.0-dev.20261201223146+cb08a649`): "ragdoll moves their entire body
  themselves, they bodies could shift on the ground, and it is especially severe when real body weight and anatomical
  joint range is on", and "when interacting with the ragdoll, it feels like the joints are being pulled into a wrong
  direction and is always strained".
- Package only: the Model Hotloader's Lua (`anatomy_model.lua`, `anatomy.lua`). Supersedes the torso's shared
  reaction of [ADR 0295](0295-realistic-ragdoll-joints.md), the wrist's axial turn of its data, round three's rest
  limits of [ADR 0298](0298-dynamic-ragdoll-collision-joints.md) and three ranges of
  [ADR 0299](0299-anatomical-joint-ranges.md) (the wrist's deviation, the ankle's inversion and eversion); the rest of
  each stands.
- Report: [realistic-ragdoll-report.md](../handover/realistic-ragdoll-report.md), "Ragdolls that move by themselves".

## Context

Each tick the joints' passive moments go into the ragdoll as equal and opposite angular impulses, one on the joint's
child body and one on its parent's side, sized as an implicit spring and damper. Two things in that made a ragdoll
move by itself, and a third kept the weighed hands and feet from resting.

**The torso shared the hips', the shoulders' and the neck's reactions.** Since round one the parent's side of those
joints was the whole torso (pelvis, both spine bodies, both clavicles), each body's share of a reaction set by its
inertia: in the first PoC run the hips' reaction alone had spun a carrier's light pelvis (about 1 kg) apart.

- **A joint pulled bodies that are not its own.** Legs pushed past their range turned the shoulders and the arms; a
  shoulder held at its stop turned the pelvis. Dragging one limb, the player felt every other joint answer.
- **The springs fed the joints energy.** A spring between two bodies only stores energy, and a damper only takes it
  out, while they push those two bodies. Pushing bodies whose angle they do not measure, they can put energy in
  whenever the torso bends, which it does all the time on the floor: the ragdoll creeps.

**Round three's rest limits.** Rest came only when no heavy body turned more than 5 degrees, no light one more than
15, and the root moved less than 1 unit in a half-second window, four windows in a row (round two: 8, 20 and 1.5), so
a creeping ragdoll stayed awake and kept creeping.

**Hands and feet held past a soft end.** The wrist modelled an axial turn of its own, which the anatomy does not have,
with soft ends at 10 degrees each way, while its build allows 25. A hand that the floor held past 10 degrees was pushed
back every tick and could not move: the implicit step, stiff there, delivers about a tenth of the end's moment a tick
against a hold. With real body weights the hand weighs about 0.4 kg instead of the carrier's 0.95 and the same pushes
shook it. The anatomical ranges of ADR 0299 let the ankle's eversion and the wrist's deviation rest 10 to 15 degrees
past their soft ends as well.

Measured in the PoC (Linlong on gm_construct, limpness 100 %, the branch's code over the package of ADR 0299 with test
switches; [the report](../handover/realistic-ragdoll-report.md#ragdolls-that-move-by-themselves)):

- Rest off, a ragdoll on its back for 16 s (run 24): the pelvis's path in the last 8 s was 0.0 units with the joints
  off and with their stiffness 0, 2.1 with the joints as shipped, 9.3 without the two-joint coupling, 34.5 with body
  weights and 11.2 with body weights and the anatomical ranges. Limpness 50 (round two's default) and 100 moved the
  same (2.2 and 2.1). So the joints' own moments drive the creep, body weights most.
- Rest off, the box's edge at the knees for 10 s (run 25): the thighs leaned 10.7 and 5.7 degrees apart with the
  shared reaction and 1.7 and 0.9 with the reaction on the parent alone; with body weights 47.4 and 20.8 against 17.6
  and 14.7. The spine's measured stiffness in place of limpness changed nothing reliably.
- Rest on, the shipped build against the reaction on the parent alone with round two's limits and the light bodies'
  floor (run 26): drops with body weights off came to rest at 9.0 s against 7.0 s; lying with body weights at 5.0
  against 3.5 s; the edge with body weights at 9.5 s with the thighs 47.9 and 21.0 degrees apart, against 4.5 s and
  5.2 and 7.7. But dropped with body weights the parent-alone build's arm never settled: a weighed clavicle (2.5 % of
  the body) alone took the shoulder's reaction and spun against its own joint's narrow limits. With the clavicle sharing
  the chest's side (run 27) every case but one rested; dropped with body weights and the anatomical ranges a hand still
  turned at up to 972 degrees a second.
- The step's large pushes (a joint's speed changed by 4 rad/s or more in a tick) on the neck, wrists and ankles, logged
  for 12 s after each release (run 28): a drop with body weights had 1,345, 1,189 of them on the two wrists' axial
  turn and 1,223 with the joint past a soft end; the same drop without body weights 129. On the box's edge one wrist's
  axial turn sat at -10.1 to -10.6 degrees, just past its soft end, for the whole case, pushed back by a 4 rad/s target
  every tick with the hand not moving. Five times the light joints' viscous damping changed none of it (1,214 in the
  weighed drop).

## Options

- **A. Keep the shared torso, loosen rest only.** The ragdoll sleeps sooner, but the cross-pull stays: the strained
  feel while held, the legs drifting apart before rest. Rejected.
- **B. The reaction on the joint's parent alone.** Physically right for every joint but the shoulder: the clavicle
  is light and its own joint holds it within a few degrees of the chest. Measured above: the arm thrashes.
- **C. The reaction on the joint's parent, a clavicle's together with the chest**, with round two's rest limits, the
  light bodies' floor, no axial turn at the wrist, and the light joints' anatomical ranges within their soft ends.
  Chosen.
- Tried for the light joints and dropped, in a LuaJIT model of one wrist: damping in proportion to the stiffness and
  a cap on the speed a joint's own moment gives it took the kick out of a release but let a steady load of 1 N m turn
  the hand all the way round; a cap by the depth past the end kept most of the kick and let the load sink the hand 34
  to 68 degrees past its end. The step must give a joint at rest a large outward speed each tick to cancel a load, and
  each of these took it away. More viscous damping did not change the pushes in the game (above).

## Decision

1. **A joint's moment acts on its own two bodies**: the child and its parent. A clavicle takes a shoulder's reaction
   together with the chest (`A.MOVES_WITH`), shared by their inertia about their common centre, and that pair's
   inertia about it is the parent side's inertia in the implicit step. The pelvis takes the hips' and the lumbar
   spine's reactions alone; the per-tick spin cap (`A.MAX_BODY_SPIN`) and the step's relaxation keep a light pelvis
   in hand.
2. **Rest within round two's limits again**: no heavy body turning more than 8 degrees, no light one more than 20,
   the root moving less than 1.5 units in a half-second window. Round three's four windows (2 s), six while the
   ragdoll hangs from a frozen body, stay.
3. **With body weights on, the head, hands and feet keep at least the carrier's inertia per kilogram and its damping**
   on each axis, where the carrier's is the larger. The other bodies keep real segments' inertias (times 3) and
   damping 0.1 and 1.
4. **The wrist models no axial turn**: its build's hard limit, 25 degrees each way, is all there is, as with the
   joints off. Its flexion and deviation stay.
5. **At the light joints the anatomical ranges stop at a soft end at most**: the wrist's deviation keeps SCMI's 35
   each way (ADR 0299 had 45 towards the ulna), the ankle's eversion SCMI's 15 (was 25) and its inversion ends with
   its soft end at 35 (was 40). Flexion and extension, the knee, hip, spine, neck and elbow keep ADR 0299's ranges.

## Consequences

- Measured in the PoC, run 29, the code as committed (12 s each; rest on; one launch, so drops are compared with care:
  the same drop varies between launches):

  | Case | Shipped (run 26) | Committed (run 29) |
  |---|---|---|
  | Dropped from 60 units | asleep at 9.0 s | 5.0 s |
  | Dropped, body weights | 9.0 s | 11.5 s |
  | Dropped, body weights and the anatomical ranges | never | 8.5 s (from 75 units: 8.5 s) |
  | On her back, body weights | 5.0 s | 3.5 s |
  | The box's edge at the knees | 3.5 s, thighs 1.5 and 2.1 degrees apart | 3.5 s, -0.2 and 1.8 |
  | The edge, body weights | 9.5 s, thighs 47.9 and 21.0 apart | 4.5 s, 7.9 and 9.8 |

  The step's large pushes on the light joints: lying with body weights 3 (run 28: 192), the edge 1 (247), the weighed
  drop 200 (1,345), with the anatomical ranges 172 and 521 (551 and 956), most of those left the feet's inversion while
  they land.
- Tests: [`test_hotloader_anatomy.py`](../../tools/tests/test_hotloader_anatomy.py.md), thirty-one LuaJIT
  scenarios: `step_light_pelvis` (the torso's shares) becomes `step_reactions` (legs pushed past their range change the
  impulses on the pelvis and the legs only, a shoulder pushed past its range those on the upper arm, its clavicle and
  the chest only; the impulses add up to nothing; no body past the per-tick cap); `light_joints` (no axial turn at
  either wrist, no push on a hand turned 20 degrees about its long axis, the light joints' anatomical ranges within
  their soft ends; it fails on the model before this decision); `weights` checks the light bodies' floor and
  `hard_limits` the new inversion.
- Not covered: the anatomical ranges' own feel in the user's game (ADR 0299 still waits for their verdict); a carrier
  whose chest is lighter than its clavicles; the feet's inversion still pushes while a foot lands on its side.
