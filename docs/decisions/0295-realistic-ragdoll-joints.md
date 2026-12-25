# 0295: Realistic ragdoll joints for Model Hotloader ragdolls (experimental, off by default)

- Status: Accepted 2026-12-01 as an experimental feature, off by default: the user's request of 2026-12-01 allowed
  committing it on `main` and shipping it in the Workshop package for them to test later, without Codex and without
  questions. Its `CHANGELOG.md` line, and so its Workshop change note (ADR 0222), waits for the user's validation.
- Amended by: [ADR 0530](0530-the-ragdoll-joints-and-the-bullet-holes-are-on-by-default.md): on by default
  (2026-12-24).
- Package only: the Model Hotloader's Lua (`mmd_hotloader/lua/mmdhl/anatomy_model.lua` and `anatomy.lua`, new; the
  add-on's autorun includes them; the ragdoll editor's Feel tab shows the switch, `physics_editor_ui.lua`; three
  texts in the seven catalogs). No natives, loader (`winmm.dll`), runtime or other part changes.
- Facts and sources: [RESEARCH.md](../RESEARCH.md), "Realistic ragdoll joints: passive joint moments, couplings and the
  relaxed hand"; report: [realistic-ragdoll-report.md](../handover/realistic-ragdoll-report.md).

## Context

The user's request (2026-12-01): "in source engine the ragdoll's rotational constraint is always a hard enforcement
without any changes in action. However, the gap is, real anatomy has: 1. Rotation of the joints can be dragged back by
muscle when reaching the muscle limit on some joints, like when opening / raising thighs. 2. Some rotation limit is
dependent on other joints, like thigh and calf's rotation. 3. Finger's rest pose can interact with gravity, environment
and is dependent on hand's joint." For Model Hotloader models only, experimental and off by default, without
interfering with the rest of the package, research and real data first.

A carrier ragdoll is Source's: 18 VPhysics bodies (`physics_profile.lua`) whose joints the `.phy` holds with fixed
per-axis limits, the same whatever the neighbouring joints do. A limb flung to its limit rests against it. The fingers
are bones without bodies: in a ragdoll they keep their bind pose relative to the hand. The Hotloader's own physics
world (Bullet, in the natives) simulates hair and clothing; the ragdoll's bodies are VPhysics', which only the game's
API reaches.

## Decision

1. **Passive joint moments, applied from Lua each tick.** For every joint but the clavicles (whose hard range is a few
   degrees), the child's rotation relative to its parent, relative to a neutral pose (the bind pose with the arms
   turned down from the model's A or T pose), is split into swing and twist about the bone; each degree of freedom
   gets the passive moment real joints show: next to nothing in the middle of the range, rising exponentially towards
   its ends, as measured.
   - Hip, knee and ankle flexion: Riener & Edrich 1999's equations, in which each joint's moment depends on its
     neighbours' angles. These are the two-joint muscles of point 2: the hamstrings limit hip flexion while the knee
     is straight (-51 N m at 90 degrees of straight-leg raise against +0.3 with the knee bent 90) and pull the knee
     into flexion; the rectus femoris couples knee flexion to hip extension; the gastrocnemius couples the ankle's
     dorsiflexion to the knee.
   - Hip adduction is resisted by 1.276 exp(-0.137 theta) N m (Mirshams Shahshahani & Ashton-Miller 2020), and hip
     rotation by van Arkel 2015's capsule data. The elbow uses Engin & Chen 1987, the wrist and forearm Formica 2012's
     stiffness; the spine, neck, shoulder, hip abduction end, knee and ankle rotation use the published ranges with
     estimated end moments. Each value's source is a comment beside it and a line in RESEARCH.md.
   - Point 1, "opening and raising thighs": a thigh spread or raised past its passive range is pulled back by a moment
     that grows exponentially with the excess, instead of resting against the hard limit.
2. **A stable impulse per degree of freedom.** Each tick the moment goes in as equal and opposite angular impulses on
   the two sides (`PhysObj:ApplyTorqueCenter`: world frame, kg m2 deg/s), as an implicit spring and damper on the
   joint's relative angular speed: stable for any stiffness, damped near the ends (a share of critical damping) plus
   each joint's own viscous damping. Moments scale with the ragdoll's mass and stature and with the server's gravity
   against Earth's (GMod's 600 in/s2 is 1.55 g), so a ragdoll sags as a real body would. Angular momentum is kept:
   the impulses are internal.
   - **Which bodies answer.** An angular impulse first turns the body it is applied to about its own centre of
     mass; the ball joints carry the rest. The step therefore uses each side's impulsive inertia: the child about the
     joint with a quarter of the mass hanging from it, and on the parent's side the bodies that take the reaction. A
     reaction on the torso (pelvis, both spine bodies, the clavicles, held together by the spine's tight hard limits)
     is shared by all of them by their inertia. A carrier's pelvis weighs about 1 kg (mass bias 1 of 74); with each
     hip's reaction on it alone, the first PoC run spun it apart within six ticks. No body is spun faster than 15
     rad/s by one tick's impulses.
   - **Rest.** Impulses keep VPhysics awake, so a pushed ragdoll never sleeps by itself, and one lying on the world
     with the moments on it never quite stops: its hands, feet and head keep flapping a little and it creeps against
     the floor's friction. In the PoC a dropped ragdoll's hands and feet still turned 5-40 degrees each half second
     after 10-14 s, where without the feature VPhysics put it to sleep after 7. It was not the wrist and ankle moments
     (off, the rest still moved), nor the impulses' sizing (by each body's own inertia), nor the speed cap. Rest is
     therefore told by how far the bodies go: when for two half-second windows in a row no body turns more than 15
     degrees and the root moves less than 1.5 units, every body is put to sleep (`PhysObj:Sleep`), which keeps the pose
     the moments gave it, and nothing is applied until something wakes it (a touch, a shot, the physgun), when it is
     simulated and watched again. Replayed on nineteen logged drops this rests them 3-6 s after they fall. A ragdoll a
     player holds is never put to sleep. A ragdoll whose root sleeps is skipped; frozen bodies are never pushed.
   - **Masses.** A ragdoll's plan (its inertias and the torso's shares) is made from its bodies' masses and kept per
     carrier and masses. The ragdoll editor applies a build by replacing the ragdoll, which is then planned anew; a
     mass changed in place (Sandbox's Weight tool on one body) is found by the one-second sweep, which plans that
     ragdoll again, since impulses sized for a heavier body would overshoot a lighter one.
   - **What stays.** The `.phy` and its hard limits are unchanged: the soft limits act inside and on top of them, and
     the hard limits remain the last stop.
3. **Relaxed fingers on the client** (point 3). For each Model Hotloader ragdoll within 1500 units, each finger joint
   is a damped spring around a resting angle, stepped each frame (sub-steps of at most 1/120 s).
   - The resting angle is the relaxed hand's (Lee 2008) plus tenodesis: the wrist's extension curls the fingers by
     Su 2005's slopes (MCP 0.30, PIP 0.43, DIP 0.16 degrees per degree), and its flexion opens them. Forearm supination
     curls them a little more (Lee 2008).
   - The springs carry the phalanges' masses (Binder-Markey & Murray 2017) under gravity and the hand's own
     acceleration, with Shi 2020's MCP stiffness, so fingers sag and swing with the hand.
   - Within 600 units, when one box test finds something solid within the hand's reach, each segment is traced and
     turned out of what it enters, and springs back when it is free.
   - Each flexion axis comes from the palm's side in the bind pose, since the carrier's finger bones do not share one
     local axis. The angles reach the bones through `ManipulateBoneAngles` on the client (drawn only, never networked),
     only when they change.
   - A hand the Finger Poser or another add-on posed is left alone, and so is one whose bones change under it.
   - A hand that has not moved for half a second, with settled fingers, costs nothing until it moves.
4. **One switch, off by default, inert when off.** The server's `mmdhl_realistic_ragdoll` (0, archived, replicated),
   shown in the ragdoll editor's Feel tab (only the game's host can set it), applies to every Model Hotloader ragdoll
   on the server: its `prop_ragdoll`s on the server, each client's client-side corpses on that client, and the
   fingers of both. While it is 0 the files only define their functions, the console variable with the server's change
   callback and the message's name, and a client reads the value once at its first entity (a one-off
   `InitPostEntity` hook that removes itself): no other hook, no timer, net message or bone manipulation exists, and
   no ragdoll is touched. Turning it on adds `Tick` (`MMDHL.Anatomy`),
   the server's `OnEntityCreated` hook, a one-second sweep (`MMDHL.AnatomySweep`) and, on clients, `Think`
   (`MMDHL.AnatomyFingers`); the server tells the clients (`mmdhl_anatomy`, one bool). Turning it off removes them
   and puts back every finger the feature posed.
5. **No native change.** Every piece has a method in the game's API: `ApplyTorqueCenter`, `GetAngleVelocity` and
   `GetInertia` for the joints, `ManipulateBoneAngles` and traces for the fingers. The Hotloader's natives own the
   hair-and-clothing world, not the ragdoll.

## Consequences

- Measured in the PoC (gm_construct, Linlong, each case with the switch off then on in one launch;
  [the report](../handover/realistic-ragdoll-report.md#measured) has every run). Off, a ragdoll rests against its
  hard stops: knees and elbows hyperextended to -10 to -23 degrees, a thigh crossed over to -72 of adduction, a leg
  raised past vertical held at the stop, spread legs left spread. On, no knee or elbow passes 0, a straight leg raised
  to 95 comes down with the knee bending to 48 within half a second, legs spread to 55 on the floor are drawn to about
  40, hanging elbows rest at 6-11 degrees with the fingers softly curled, and fingertips stay above the floor.
- A dropped ragdoll rests and sleeps 3-6 s after it lands (5.5 s in the final run; a pile of ragdolls up to about
  11 s), in the pose the moments gave it; touching it wakes it. A ragdoll a player holds is never put to sleep, so its
  hands or feet may flap a little where they drag along the world.
- Cost (PoC): a moving ragdoll 0.12-0.13 ms a server tick and 0.15-0.21 ms a frame for its fingers near the camera
  (four moving: 0.25-0.31 ms and 0.5-0.8 ms); a sleeping one about 0.012 ms a tick and 0.035 ms a frame; nothing at
  all while the switch is off.
- The hard limits still decide where a joint stops at worst; where the carrier's are narrower than the anatomical
  range (the shoulder, the spine) the soft limits act mostly as mid-range stiffness and damping.
- The fingers draw a relaxed hand: they do not touch anything physically, and a hand's collision hull is unchanged.
- The Riener & Edrich constants leave 6-10 N m of flexion at the neutral pose: a ragdoll hangs and lies with its hips
  and knees a little bent, as a limp body does.
- The values without an in-vivo measurement (shoulder, spine and neck ends, hip abduction end, finger damping, the
  thumb's CMC) are estimates within the published ranges, marked so in the data and in RESEARCH.md.
- Tests: [`test_hotloader_anatomy.py`](../../tools/tests/test_hotloader_anatomy.py.md) (sixteen LuaJIT scenarios:
  Source's angle convention, swing and twist, the frame and palms, known poses on both sides, the moments' shape,
  Riener & Edrich's published values and couplings, internal impulses, a spread leg pulled back, the light pelvis,
  the fingers' rest, tenodesis, sag and contact, the switch in both realms with a mass changed in place, and rest).
- The changelog line waits for the user: until they have tried it, the feature is in the package and on `main` but
  not in the Workshop change notes.

## Alternatives not taken

- **Changing the `.phy`'s limits** (wider hard limits, or per-pose limits): a carrier rebuild per change, no coupling
  between joints, and still a hard stop.
- **Physics bodies for the fingers**: thirty more bodies and constraints per ragdoll in a new carrier format, for what
  is drawn; the hand's hull already collides.
- **Natives**: the ragdoll's bodies are VPhysics', which the Hotloader's natives do not own; Lua reaches every method
  needed.
