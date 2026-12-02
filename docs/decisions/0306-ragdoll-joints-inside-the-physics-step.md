# 0306: The ragdoll joints act inside the physics step

- Status: Accepted 2026-12-02. The user's "Yes, try it" to the follow-up ADR 0304 left open: "Try the native force
  path to stop the lying ragdoll's creep?"
- Package only: the Model Hotloader's Lua (`anatomy.lua`). No native module was needed: a scripted entity's motion
  controller, which Lua has, reaches a `prop_ragdoll`'s bodies. Supersedes how [ADR 0295](0295-realistic-ragdoll-joints.md)
  put the server's moments into the game (one angular impulse per body before each tick); the step itself
  ([ADR 0304](0304-passive-ragdoll-joints.md)) is unchanged.
- Report: [realistic-ragdoll-report.md](../handover/realistic-ragdoll-report.md), "Joints inside the physics step".

## Context

ADR 0304 made the joints passive and left one thing: the step reached the game as one angular impulse per body
(`PhysObj:ApplyTorqueCenter`) before each physics tick. A ragdoll lying on the floor presses some joints into it (a
straight knee, the heel), so every tick the floor took a push, and with "Freeze ragdolls that have stopped" off the
ragdoll crept: 1.3 to 6.2 units in the last 10 s of 20. Two ragdolls stacked kept moving too, and nothing ever let the
engine put a ragdoll to sleep, because each impulse woke it.

A force inside the engine's step was the candidate, and Lua's way to one, a motion controller, had seemed closed: on the
`prop_ragdoll` itself it starts and takes the 18 bodies, but its `PhysicsSimulate` is never called (run 38). The
ragdoll is not a scripted entity, and `PhysicsSimulate` is a scripted entity's hook.

PoC runs 39-41 (gm_construct):

- **Inside the step does not walk.** Two crates side by side on the floor, joined by a ball joint, given equal and
  opposite steady angular accelerations (150 and 500 degrees a second squared, about the vertical and about a
  horizontal axis) for 12 s: as a velocity change before each tick they travelled 7.3 to 19.3 units and turned 2 to 9
  degrees; through a scripted crate's motion controller, inside the step, 0.01 to 0.03 units and 0.0 to 0.3 degrees;
  kept awake with no push at all, 0.00 (run 40). In run 39 the controller's crates fell asleep after the drop (46 to 86
  calls in 13 s): the engine calls no controller for a sleeping body.
- **A scripted entity's controller takes another entity's bodies.** A hidden scripted entity started a motion
  controller and added a Linlong ragdoll's 18 bodies; the engine called its `PhysicsSimulate` for each of them in each
  physics step (4,608 calls in 256 steps, 18 a step), with the step's time (0.015 s) (run 41).
- **The same speed change.** On a floating crate, `ApplyTorqueCenter` of the inertia times (60, 40, 80) degrees a
  second gave (59.3, 39.5, 79.0); a controller returning (60, 40, 80) over the step's time as `SIM_LOCAL_ACCELERATION`
  for one step gave (59.3, 39.5, 79.0) (run 41).
- **The ragdoll stops creeping.** The packaged step applied through such a controller against the published package's
  impulses, "Freeze ragdolls that have stopped" off, the pelvis's net move in the last 10 s of 20:

  | Case | Impulses before each tick (published) | Inside the step |
  |---|---|---|
  | On its back (twice) | 2.75, 1.29 units | 0.00, 0.00 (asleep after about 4 s) |
  | Two stacked | 0.41, 3.25 | 0.00, 0.00 |
  | Dropped from 60 units | 0.66 | 0.00 (asleep after about 4 s) |
  | Two stacked: the joints' relative spin at 20 s (sum, degrees a second) | 113.2, 34.2 | 1.4, 6.6 |

## Options

- **A. A native motion controller.** The Hotloader's server natives create one through VPhysics
  (`IPhysicsEnvironment::CreateMotionController` with an event handler of ours), with its slots pinned per game build
  as the bridge pins its own. The same engine path as B, plus vtable slots to keep, a native build and the natives'
  checks. Not needed once B was measured.
- **B. A hidden scripted entity's motion controller, from Lua.** Chosen.
- **C. Keep the impulses and let rest hide the creep** (the freeze). Rejected in ADR 0304: it freezes a ragdoll
  mid-motion and does nothing with the setting off.

## Decision

1. **A driver per ragdoll.** On the server each ragdoll the joints move gets a hidden entity of the class
   `mmdhl_ragdoll_joints` (`A.DRIVER_CLASS`), registered the first time a ragdoll is taken, so while the switch is off
   the game has no such class. It is never sent to a client, is not solid, draws nothing, is not spawnable, takes no
   tools or physics gun, is never copied by the duplicator, and goes when its ragdoll goes (`DeleteOnRemove`). Its
   motion controller takes the ragdoll's 18 bodies.
2. **The step inside the engine's step.** The engine calls the driver's `PhysicsSimulate` for each awake body in each
   physics step. The first call of a step reads the bodies and runs `A.Step` as the tick did; each body's call returns
   its impulse turned into the body's own frame, over its inertia, per second of the step
   (`SIM_LOCAL_ACCELERATION`), the speed change `ApplyTorqueCenter` gave it. A body served already in this step marks
   the next one. A sleeping body gets no call, so a ragdoll at rest stays asleep until something wakes it.
3. **The tick decides.** The tick still reads the bodies, keeps rest ("Freeze ragdolls that have stopped") and the held
   state as before, and says whether the step applies: not while the ragdoll sleeps or rests settled.
4. **Failures.** A step that fails inside the engine's call returns nothing for every body and is not tried again; the
   tick then drops the ragdoll with one message, as before. A driver removed by something else (a map cleanup) lets the
   ragdoll go, and the sweep takes it again with a new one. The switch off, `active.lua` taking a ragdoll over
   (`A.Untrack`) and a ragdoll that is no longer the Hotloader's remove its driver; drivers nothing tracks (the file
   loaded again by Lua's refresh) are removed when the joints go on, so no ragdoll is pushed twice.
5. **Where there is no driver.** Where the game makes no entity (none left) the server's ragdoll gets the impulses
   before each tick, as before. A client's own client-side corpses keep them too: this change is the server's.

## Consequences

- Measured with the branch's own driver ("Freeze ragdolls that have stopped" off unless said; the pelvis's net move in
  the last half of each case):

  | Case | Impulses before each tick | This decision |
  |---|---|---|
  | On its back, 20 s (run 42) | 2.75, 1.29 units (run 41) | 0.00, 0.00; asleep within 5 s |
  | Dropped from 60 units, 14 s (run 43, five each) | 1.70-6.04 units; the joints' relative spin at 14 s 17-118 degrees a second | 0.00-0.04; under 0.3 degrees a second in four, one asleep; one foot kept fluttering at 70 |
  | Two stacked, 14 s (run 43, two each) | 1.50-4.72 units; 47-226 degrees a second | 0.00; both pairs asleep |
  | Dropped and stacked, 20 s (run 42) | | 0.00-0.01; a foot fluttering at 27-34 in each |
  | The freeze on: dropped, on its back, the knee edge with body weights off and on (run 42) | | asleep within 6 s; the calves 8-13 degrees from vertical on the edge (6-25 in earlier runs) |

  A ragdoll left on the floor stays where it comes to rest, and the engine often puts it to sleep a few seconds later,
  as it does an ordinary ragdoll; the impulses before each tick never let it. Now and then a foot that came to rest
  against the floor keeps fluttering (30-70 degrees a second) without moving the body; the impulses before each tick
  showed the same in wrists and feet in every drop. With the freeze on, rest works as before, and a ragdoll the engine
  already put to sleep is simply skipped. The switch off removed the driver and left the ragdoll (run 42).
- Cost: one Lua call per awake body per physics step (18 for a ragdoll) and one step, as the tick ran before; a
  sleeping ragdoll costs nothing in the physics step. One extra entity per moved ragdoll, server side only.
- Tests: [`test_hotloader_anatomy.py`](../../tools/tests/test_hotloader_anatomy.py.md), thirty-four LuaJIT scenarios;
  `driver` is new and fails on the module before this decision: no class or entity while off; one driver taking the
  18 bodies in order, deleted with the ragdoll, hidden and never copied; no impulse from the tick; one step per
  physics step; each body's acceleration times the step's time and its inertia equal to the impulse the tick gave
  before, in the body's frame; a frozen body and a sleeping ragdoll get nothing; a failing step returns nothing, then
  one message and the driver gone; a removed driver replaced by the sweep; untracking and the switch off remove it;
  an orphaned driver is removed when the switch goes on.
  The other scenarios keep the impulses before each tick (their game makes no entity).
- Not covered: the user's game; multiplayer; characters other than Linlong; clients' own corpses; the anatomical
  ranges (ADR 0299, still waiting for the user's verdict) together with this change; the driver's own cost in the
  physics step (not measured; the tick's hook took 52-85 microseconds a tick with one or two awake ragdolls and 16-20
  with one asleep, run 42). Left: the occasional fluttering foot.
