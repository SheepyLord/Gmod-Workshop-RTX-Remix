# 0304: Passive ragdoll joints: forces from one potential, applied in turn

- Status: Accepted 2026-12-02. The user's report on the build of ADR 0301: "Ragdoll still shifts herself on the
  ground. Even when "Freeze ragdoll" on she will stop in a few seconds, but this is a problem when: 1. Freeze ragdoll
  is off. 2. Two ragdolls stacking onto each other", "freezing ragdolls in action is very unnatural, and it looks like
  something is causing the ragdoll to never settle, even in a pose that should not cause any joint limit", "Note that
  a ragdoll itself should be unconscious, itself does not want to contract the muscle, and the force is from the
  muscle being overstretched, the force from joint rotation limit are all passive. Ragdoll should not shift itself on
  the ground."
- Package only: the Model Hotloader's Lua (`anatomy_model.lua`, `anatomy.lua`). Supersedes how
  [ADR 0295](0295-realistic-ragdoll-joints.md) put Riener & Edrich's equations and every joint's moment into the
  step (each term on one joint, along fixed axes, all joints at once); the rest of it stands, and so does
  [ADR 0301](0301-a-ragdoll-joint-pulls-only-its-own-bodies.md).
- Report: [realistic-ragdoll-report.md](../handover/realistic-ragdoll-report.md), "Passive joints".

## Context

The user's principle is the test: elastic tissue and dampers can store energy and lose it, never make it, so a
ragdoll left alone must come to rest, and nothing inside it can move it over the floor. Three things in the joints'
step broke it, and a fourth, how the step reaches the game, is left.

- **The two-joint coupling did work.** Riener & Edrich fitted the hip's, the knee's and the ankle's equations one
  joint at a time, and their cross terms disagree: at neutral the hip's moment changes with the knee at 0.072 N m a
  degree, the knee's with the hip at 0.132. Elastic tissue has the two equal. Driven round 30 by 30 degree loops in
  the harness's LuaJIT model, the moments did 2.4 J of work round hip and knee and 4.6 J round knee and ankle (at
  limpness 100 %; 0 with the coupling off).
- **Moments along fixed axes did work.** Each degree of freedom's moment pushed along the axis it has at the
  neutral pose, while its angle (a projection of the swing's rotation vector, or the twist) changes along another
  direction once the joint is far from neutral. The same loops: 11.6 J round the hip flexed 90 and abducted 30, 14.1 J
  round one circle of a thigh held near the end of its rotation, with the coupling off too.
- **The joints were applied all at once.** Each joint's correction was worked out from the tick's angular velocities
  and all were applied together. A body several joints share got each of their corrections: the pelvis, 0.95 kg on
  the carrier, takes the lumbar spine's and both hips' (since ADR 0301), and spun against still neighbours at 6 rad/s
  it was pushed back at 9.8 rad/s in the harness. In the game its average spin over a dropped ragdoll's last 10 s was
  113 to 460 degrees a second: shaking in place.
- **What is left: pushes against the floor.** The step reaches the game as one angular impulse per body before each
  physics tick. A ragdoll lying on the floor presses some joints against it (a straight knee near its end, the heel on
  the floor), so the step pushes them every tick and the floor takes it every tick. Lua has no force that acts within
  the engine's step for a `prop_ragdoll`: a motion controller starts and takes its 18 bodies, but its
  `PhysicsSimulate` is never called for one (run 38).

PoC runs 30-35 (Linlong on gm_construct, limpness 100 %, "Freeze ragdolls that have stopped" off unless said;
[the report](../handover/realistic-ragdoll-report.md#passive-joints)):

- **The angular velocities are read right.** Floating in zero gravity with the joints off, the velocities the
  feature reads (each body's local degrees a second turned to the world by its orientation) agree with each body's
  turn between ticks to 0.996 (errors of about 5 degrees a second on 45); with the joints on 0.990 (run 31). The
  user's question about a local or global axis: the axes are right, here and in the hard ranges (ADR 0299's runs 21
  and 22 drove every joint into its stops).
- **The build before this decision** (run 30): on its back the joints' relative spin never settled (bursts to 190
  degrees a second at 10-12 s) and the pelvis moved 3.9 units in the last 10 s; two ragdolls stacked kept 100-470
  degrees a second for all 20 s, their pelvises rolling at 380-440 degrees a second on average and moving 11.5 and
  10.9 units in the last 10 s.
- **What makes a lying ragdoll slide** (run 33): with the joints off and every body woken each tick, it did not move
  (0.0 units a second); with the joints' stiffness at 0 (damping only), it did not move; with small zero-sum random
  turns each tick (10 degrees a second), it slid at about 1 unit a second; with the joints as built, 0.4-0.7. Per-tick
  pushes against the floor make it creep, as vibration walks a thing over a table.

## Options

- **A. Keep the step, let rest (the freeze) hide it.** It stops a ragdoll only once it is still enough, freezes it
  mid-motion, and does nothing with the setting off or under another ragdoll. Rejected.
- **B. Drop the coupling.** Passive for the coupling, but loses the two-joint behaviour the user kept (a raised
  straight leg bends at the knee, a calf over an edge hangs), and the fixed axes and simultaneous joints stay.
  Rejected.
- **C. Make the forces passive by construction and apply them in turn.** Chosen.
- Tried and dropped (run 35, each case with and without, in one launch): slack tissue at full limpness (a term pulls
  nothing until half its end value) and quiet ticks (a tick of negligible impulses applies none, so the engine could
  put a still ragdoll to sleep). On its back the ragdoll moved 3.74 units in the last 10 s with them against 1.35
  without; the drops and stacks were within the cases' spread.

## Decision

1. **The coupling as elastic elements.** Each published term is one tissue, the exponential of a combination of the
   angles of the joints it crosses. On its own joint it pushes with the published term; on another joint it names
   with `(sign / c_own) * c_j * (exp(x) - exp(x0))`, `x0` being `x` with its own joint's angle at 0. Both are the
   gradient of one potential, and with its own joint at neutral it adds nothing to the others, so each joint's moment
   with its neighbours at neutral is the published one. Kept: the hip's two terms (hip flexors with a little rectus
   femoris; the hamstrings) on hip and knee; the knee's flexion end (quadriceps, rectus femoris) on knee and hip; the
   ankle's dorsiflexion term (triceps surae with the gastrocnemius) on ankle and knee. The knee's own extension term
   keeps only its knee angle: its published dependence on hip and ankle lumps the hamstrings and the gastrocnemius,
   which the hip's and ankle's elements carry. Two coefficients under 0.001 a degree are left out.
2. **Each moment along its angle's gradient** (`A.JointGradients`): how the angle changes with a small turn of the
   child about the world's axes, by central differences each tick. The step reads the angle's own rate from it and
   pushes along it, so the moments are the gradient of the joints' potentials however the angles are measured. At
   the neutral pose each gradient is its degree of freedom's axis (the harness checks it), so a joint near neutral
   moves as before.
3. **The joints in turn** (Gauss-Seidel): each degree of freedom reads its rate from the angular velocities the ones
   before it this tick left, each body turned by its impulse about its own centre, as a pure angular impulse first
   turns it.
4. **The spin cap scales the whole tick**: past `A.MAX_BODY_SPIN` every impulse is scaled by one factor, so each
   joint's pair still adds up to nothing (scaling one body's sum alone gave the ragdoll a turn of its own).

## Consequences

- The harness's loop test: every loop above does under 0.02 J (0.000 to three places) with limpness 0 and 100 and
  the coupling on and off.
- Measured in the PoC, the published package and this decision through the same probe (each a sample; a drop or a
  stack varies from launch to launch):

  | Last 10 s of 20, "Freeze ragdolls that have stopped" off | Published package (run 36) | This decision (runs 35, 37) |
  |---|---|---|
  | On its back: the pelvis's net move | 3.9, 5.0 units | 1.4, 6.2, 3.9 |
  | Dropped from 60 units | 4.4, 3.9 | 0.5, 2.2, 3.3 |
  | Two stacked (each body): median, range | 2.9, 0.7-13.2 (8) | 2.2, 0.3-6.1 (12) |
  | Two stacked: the joints' relative spin at 20 s | 22-1,147 degrees a second | 18-312 |

  The stacked pairs' worst cases are gone (the published package's reached 1,147 degrees a second and 13.2 units),
  drops come to rest nearer where they land, and a ragdoll on its back creeps about as before.
- Tests: [`test_hotloader_anatomy.py`](../../tools/tests/test_hotloader_anatomy.py.md), thirty-three LuaJIT
  scenarios: `passive` (the loops; at the neutral pose each gradient is its axis, of length 1) and `step_in_turn` (a
  spinning pelvis pushed back no harder than 1.2 times what stops it) are new and fail on the model before this
  decision; `settings_step` reads the legs' own pushes with the damping off, now that the hips' dampers answer what the
  lumbar spine did to the pelvis this tick; `riener` unchanged: the published moments at its postures hold.
- Not covered: the user's game; characters other than Linlong; multiplayer; the anatomical ranges (ADR 0299, still
  waiting for the user's verdict) together with these changes. Left: the pushes against the floor above; a lying
  ragdoll with "Freeze ragdolls that have stopped" off still moves a little (1.4-6.2 units in the last 10 s against the published package's 3.9-5.0). Applying the moments inside
  the engine's step would end it; Lua reaches no such force for a `prop_ragdoll`.
