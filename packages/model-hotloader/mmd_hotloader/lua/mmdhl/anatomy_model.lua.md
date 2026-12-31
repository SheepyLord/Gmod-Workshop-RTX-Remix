# anatomy_model.lua

The data and math of the dynamic ragdoll collision joints (the realistic ragdoll joints of
[ADR 0295](../../../../../docs/decisions/0295-realistic-ragdoll-joints.md),
[ADR 0296](../../../../../docs/decisions/0296-realistic-ragdoll-settings-and-rest.md) and
[ADR 0298](../../../../../docs/decisions/0298-dynamic-ragdoll-collision-joints.md)): on by default since ADR 0530, Model
Hotloader ragdolls only. It uses no game API, so
[`tools/tests/hotloader_anatomy_harness.lua`](../../../../../tools/tests/hotloader_anatomy_harness.lua.md) runs it under
LuaJIT; [anatomy.lua](anatomy.lua.md) applies it in the game. It defines `mmdhl.anatomy` and returns it.

- **Conventions:** body `i` (0..17) is the carrier's `PhysObj` `i` (`physics_profile.lua`). Vectors and quaternions
  are plain numbers (`x,y,z,w`); a body's quaternion maps its own frame to the world. Angles are degrees; moments are
  newton metres for a 70 kg, 1.75 m adult in Earth's gravity.
- **The frame:** `A.Frame(rig)` gives the character's forward, left and up in model space from the bind pose in
  `rig.json`: up is the model's Z (pelvis to head when that is not near Z), left runs from the right shoulder to the
  left, forward is left x up. `A.Palm(rig, side)` gives the palm's normal and the thumb's (radial) side from where the
  fingers start.
- **The plan:** `A.Setup(rig, mass, own, com)` makes a ragdoll's plan from its rig and, when known, its bodies' masses,
  mean principal inertias and centres of mass. The neutral pose is the bind pose with each upper arm turned to hang
  down; for each joint it keeps the neutral relative rotation, each degree of freedom's axis in the parent's frame (a
  swing's axis turns the bone's far end towards a named direction: forward, back, up, down, left, right, lateral,
  medial, palm, radial) or a twist's sign, and the inertia of each side about the joint. A third kind, `cone`, is the
  size of the bone's swing from its neutral direction, whichever way (an end only; the hip's `fold` since
  [ADR 0369](../../../../../docs/decisions/0369-a-hip-folded-past-its-swing-end-is-pushed-back.md); its inertias are
  taken about the flexion's axis). It also gives the plan's
  stature and moment scale (mass / 70 times stature / 1.75).
- **Angles:** `A.Angles(plan, q)` reads every joint's angles from world quaternions: the child relative to its parent,
  relative to the neutral pose, split into swing (a rotation vector, projected on the joint's axes) and twist about the
  bone. `A.JointAngle` reads one. `A.JointGradients(j, a, b)` gives how each of a joint's angles changes with a small
  turn of its child about the world's axes (radians per radian, central differences of `A.GRAD_STEP`), into `j.grad`
  ([ADR 0304](../../../../../docs/decisions/0304-passive-ragdoll-joints.md)); at the neutral pose each is its degree
  of freedom's own axis.
- **Moments:** `A.Moment(e, t, r)` is one degree of freedom's passive moment and slope: two exponential ends (`mlo`
  at `lo` rising `blo` a degree past it, `mhi` at `hi`) and, where measured, a linear stiffness (`kl`, `kh` about `c`).
  `A.Moments(plan, opts)` adds `A.COUPLED`: Riener & Edrich 1999's hip, knee and ankle constants and, since ADR 0304,
  their terms as elastic elements (`plan.elements`): each an exponential of the angles of the joints its tissue
  crosses, pushing its own joint with the published term and each other joint with the moment that makes the pair the
  gradient of one potential, less its value with its own joint at 0, so each joint's moment with its neighbours at
  neutral is the published one (the hip flexors and hamstrings on hip and knee, the quadriceps on knee and hip, the
  triceps surae on ankle and knee; the knee's own extension term on the knee only). The paper's equations, fitted one
  joint at a time, did work round closed loops of the leg. Limpness `r` (`opts.limpness`, 0-1;
  [ADR 0296](../../../../../docs/decisions/0296-realistic-ragdoll-settings-and-rest.md)) lets go of the pull inside a
  joint's normal range: an exponential term `v` whose value at the end of the range is `ends` (`mlo`, `mhi`, or each
  Riener term's fourth value) becomes `v (1 - r + r min(1, v / ends))` (`A.Relaxed`), whole from the end on; the
  central stiffness and Riener's constants are scaled by `1 - r`. `opts.coupling` (0-1) scales how much a coupled
  element follows the neighbouring joints' angles and pushes them.
- **Resolved pose** ([ADR 0755](../../../../../docs/decisions/0755-posture-from-passive-joint-moments.md)).
  `A.Passive(plan, q, opts, scale, sample)` calls `A.Angles` and `A.Moments`. The optional sample receives
  each joint's strongest resisting axis, local angle, current soft range, scaled moment and slope, side and
  normalized resistance. The coupled ranges use the same exponents as the solver, at the current neighbouring
  angles. The extra arm elevation spring uses the chest frame. The plan's working tables can be reused
  immediately. No angular velocity, muscular demand, damping or positional correction enters the observation.
- **The step:** `A.Step(plan, q, w, frozen, dt, scale, out, opts, muscles, sample)` gives each body's angular impulse (N m s, world)
  for one tick (`muscles`, ADR 0532, nil for a limp body: what a character that is awake wants of its joints,
  [life_body.lua](life_body.lua.md)'s `B.Moments(plan, muscles, frozen)`, added after the passive observation and before solving the step; `opts`, nil as measured: `limpness` and `coupling` as above, `stiffness` on every moment and slope,
  `legs`, `arms`, `trunk` on top of it by `A.REGION`, `damping` on the joints' damping): for each degree of freedom an
  implicit spring and damper (damping a share `A.DAMPING_RATIO` of critical near the ends, plus the joint's own viscous
  damping) on the angle's own rate, times `A.RELAX`, pushed along the angle's gradient (`A.JointGradients`; ADR 0304:
  along the degree of freedom's fixed axis, a thigh circling near the end of its rotation took 14 J a circle), on
  the child and, equal and opposite, on the parent: the joint's own two bodies. The joints are applied in turn (ADR
  0304): each reads its rate from the angular velocities the ones before it this tick left, each body turned by its
  impulse about its own centre, so a body several joints share (the pelvis: the lumbar spine and both hips) is not
  corrected once by each; a clavicle shares a shoulder's
  reaction with the chest it is held to (`A.MOVES_WITH`, by their inertia; ADR 0301; until then the whole torso shared
  the hips', the shoulders' and the neck's reactions, so a hip pulled the shoulders and the bending torso fed the joints
  energy). Each side's
  inertia is the impulsive one: the child about the joint with a quarter of the mass hanging from it, the parent (with
  the chest for a clavicle). A
  frozen side takes nothing. No body is spun faster than `A.MAX_BODY_SPIN` rad/s by one tick: past it every impulse
  of the tick is scaled by one factor, so each joint's pair still adds up to nothing (ADR 0304); capped exponents and
  speed changes keep a broken input finite. The moments are the gradient of the joints' potentials and the dampers
  only take energy out, so a ragdoll left alone comes to rest by itself.
- **Shoulder elevation.** The plan remembers the direction from shoulder to elbow on each arm and the up
  direction of the chest. `A.Step` measures the angle between the arm and chest down, so the limit follows a
  character lying on either side or hanging upside down. Beyond `A.ARM_ONSET` (95 degrees) the arm and
  chest receive opposite angular impulses. The extra restoring torque is `90 e² / (900 + e²)` N m for `e`
  degrees past the onset, scaled by body size, mass, gravity and the player's stiffness settings. Damping
  also follows the load to slow the return of a raised arm as the torque curve flattens. Below the onset it
  adds no force or damping. A frozen arm or one with a custom joint range keeps its pose. The
  existing sleep and spin limits still apply.
- **Fingers:** `A.SetupHand(rig, side, stature)` makes a hand's five chains (each bone's bind transform relative to its
  parent, flexion axis in its own frame, bind flexion, the segment itself (`reach`), length, mass), for the relaxed fingers here
  and for the hands of a driven body ([active_hands.lua](active_hands.lua.md)). It is the one place in Lua that says which way a
  finger bends (ADR 0585): the fingers towards the palm (`A.FINGER_TOWARDS`), the thumb's base before the palm and across it, its two
  other joints across the hand, towards the index finger, where its pad faces (`A.THUMB_TOWARDS`). The last phalanx runs on from the
  one before it: a rig's end bones carry the reference skeleton's axes, the same in every character, and say nothing of the
  phalanx. The thumb's base is counted from the bind pose, and a thumb modelled more bent than a relaxed one stays as it is.
  `A.FINGER_DATA` holds each joint's resting angle (`rest`: a gentle cascade from the index to the little finger) and `base`, what
  the states of a driven hand are shares of. `A.FingerPose` places a
  finger from the hand bone's world transform and its angles; `A.FingerTargets` gives the resting angles for a wrist
  extension and a forearm supination (tenodesis), the anatomical flexion scaled by the finger curl setting; `A.FingerStep` steps the angles under gravity and the hand's
  acceleration with an implicit spring and a damper a share `A.FINGER_DAMPING_RATIO` of critical, within the limits;
  `A.ContactCorrection` gives the turn that puts a segment found entering a surface on it.
- **High heels (ADR 0298):** `A.Heel(rig, frame)` gives how far the bind pose holds the feet plantarflexed, the same for
  both feet; `A.Setup` stores it in `plan.heel` (bodies 14 and 17), with `plan.heelWhy` when a foot was not read, and
  sets the ankle's flexion `offset` to minus that, so its angles are read from the anatomical neutral. It reads the
  foot's own shape, not the toe bone: `A.FootHull` puts the foot body's hull from `rig.json` (bone space) into model
  space, the ground is the lowest point of both feet's hulls, and `A.FootShape` measures the angle from the ankle down
  to the foot's front tip. The toe bone only checks the foot (ahead of the ankle, near the ground, within the foot's
  length, not beside it); a foot whose bones or hull fail a check (an ankle at no ankle's height, a tip too close or
  too far, a hull marked for review) is not read. Where both feet are read the smaller heel counts, where one is, that
  one. `A.FLAT_TIP_PITCH` (36) is a flat-footed character's angle, `A.HEEL_GAIN` (0.75) how much of a plantarflexion
  the angle shows, `A.HEEL_MIN` (3) the dead band, `A.HEEL_MAX` (35) the cap.
- **Anatomical joint ranges (ADR 0299):** `A.HARD_LIMITS`, for each carrier body with a joint, the constraint ranges on its own x, y and z widened to the normal range of motion and about 5
  degrees more, never narrower than SCMI's, and at the light joints never past a soft end (ADR 0301: the wrist's
  deviation keeps SCMI's, the ankle's eversion SCMI's 15 and its inversion ends at its soft end, 35); the comment above
  it names each axis's motion and sign, measured on the rig frames and in the game. The shoulders since ADR 0532: SCMI's
  ranges about the A pose left out arms that hang and a hand on the belly. The current settings mirror the upper
  arms' x and y ranges and narrow the collarbone motion. They match `active_model.lua`'s `M.SHOULDERS`.
  `A.CustomShoulder` recognises older automatic shoulders by all six zero-friction ranges of that arm and
  collarbone. An edited axis stays with its model. `A.WithHardLimits(profile)` adds them to a physics profile (schema 1) in every axis the profile
  does not set (friction 0), the profile's own values winning; `A.WithoutHardLimits(profile)` takes off exactly those
  (`{}` when nothing of the player's own is left).
- **Body segments (ADR 0298):** `A.SEGMENTS` holds de Leva 1996's female segment parameters for each body (mass share,
  radii of gyration about the sagittal, transverse and longitudinal axes); `A.Segments(rig, stature)` turns them into
  each body's share of the mass and its principal moments of inertia per kilogram about the body's own axes (each axis
  takes the radius of the anatomical axis it lies closest to in the bind pose), from the rig's segment lengths
  (`anatomy.lua`'s body weights setting uses them).
- **The data** (end of the file): `A.JOINTS` (spine, neck, shoulders, elbows, wrists, hips, knees, ankles; the
  clavicles, and since ADR 0301 the wrist's axial turn, are left to their hard limits; since ADR 0369 each hip's
  swing ends at 85 degrees from hanging, flexion and abduction together; since ADR 0532 an elbow is held from bending to the side,
  which the game's joint allows with a forearm that may turn), `A.COUPLED`, `A.SEGMENTS` and `A.FINGER_DATA` (the relaxed fingers: Lee
  2008's pattern scaled to Su 2005's relaxed means since ADR 0298), each with its source in a comment and in
  [RESEARCH.md](../../../../../docs/RESEARCH.md), "Realistic ragdoll joints (ADR 0295)".

A hand whose finger bones sit on one point, or that has none, gives no palm (`A.Palm` returns nil). `A.DirectionVector`
then answers nil for `PALM`, `RAD` and their opposites, and `A.Setup` returns nil with the reason (`elbow sup: no PALM
direction (the hand's fingers give no palm)`), which `anatomy.lua` says once and keeps: that ragdoll gets no realistic
joints. Before, the direction raised an error, every frame on the client and at each second of the server's sweep
(the code validation of 2026-12-01, H1).
