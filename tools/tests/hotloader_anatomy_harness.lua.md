# hotloader_anatomy_harness.lua

A LuaJIT harness for the Model Hotloader's dynamic ragdoll collision joints, the realistic ragdoll joints of
[ADR 0295](../../docs/decisions/0295-realistic-ragdoll-joints.md),
[ADR 0296](../../docs/decisions/0296-realistic-ragdoll-settings-and-rest.md) and
[ADR 0298](../../docs/decisions/0298-dynamic-ragdoll-collision-joints.md), run by
[test_hotloader_anatomy.py](test_hotloader_anatomy.py.md).

```powershell
luajit tools\tests\hotloader_anatomy_harness.lua <scenario> packages\model-hotloader\mmd_hotloader\lua\mmdhl
```

It loads `anatomy_model.lua` (no game API needed) and builds a synthetic carrier rig in memory: a 1.6 m ValveBiped
skeleton in an A pose with the importer's conventions (model space left +X, up +Z, the character facing -Y; each limb
bone's X along the limb), its 18 physics bodies, five three-bone fingers a hand and each foot body's hull (in the
foot bone's space, as `rig.json` has it). `makeRig(pose)` takes `heel` (degrees of plantarflexion in the bind pose,
for both feet or by side: the ankle raised and the foot's front tip brought closer, so `A.Heel` reads that heel),
`ankle` (the heeled ankle's height), `toe` (the toe bone near the `tip`, the default, at the `ball`, `behind` the ankle
or `past` the foot's tip, for both feet or by side), `review` (a side's hull marked for review) and `nohull`. Poses are
made by turning a body and everything below it about a model-space axis. The stubbed bodies keep their mass, inertia,
damping and frozen state. Assertions never depend on the order of `pairs()`.

One scenario per run; it prints `PASS <scenario>` or fails with `FAIL <scenario>: <why>`:

| Scenario | Checks |
|---|---|
| `angles_source` | `AngleQuat` is the SDK's `AngleMatrix` (forward, left, up columns); `QuatAngles` gives the rotation back |
| `swing_twist` | known swings and twists come apart again |
| `frame_and_palm` | the character's forward, left and up; both palms face down and in with the thumb forwards in the A pose |
| `angles_injected` | the bind pose reads 0 everywhere (the shoulders 53 degrees of abduction, the A pose); hip flexion, abduction and rotation, knee and ankle flexion, spine and neck, the shoulder from its A pose down and forwards, elbow and wrist read back their known angles on both sides, and nothing else of the joint moves |
| `moment_shape` | each one-joint degree of freedom pushes back past both ends, stiffens towards its end and is nearly free in the middle |
| `riener` | Riener & Edrich 1999's published moments at known postures, both legs, and the hamstring and gastrocnemius couplings |
| `step_internal` | 200 random poses and spins: the impulses sum to nothing and are finite |
| `hip_fold` | ADR 0369: each hip's `fold` reads the size of the thigh's swing (0 hanging, 100 flexed 100, 30 abducted 30, nothing for a turn about the thigh, the angle between the thigh's directions for abduction and flexion together, `A.JointAngle` alike); its end gives 12 N m at 85 and more than 130 at 120, next to nothing at 60 with the pull inside the range let go; a thigh folded 120 with the knee bent 130, at limpness 100: the hip's own terms under 15 N m, the end more than 130 |
| `step_returns` | a leg spread to 70 degrees (a toy: the leg as one body about a held pelvis) is back near its range within a second, does not swing past the other end and comes to rest; one inside its range stays nearly put |
| `passive` | the joints are passive (ADR 0304): the left leg driven round closed loops (hip and knee at 0, 60 and 90; knee and ankle at 0 and 60, 20; hip flexion and abduction round 90 and 30; a circle of the thigh at 60 degrees with its rotation at 35), the moments the step pushes with (each along its angle's gradient) do under 0.02 J of work, at limpness 0 and 100 and with the coupling off; at the neutral pose each angle's gradient is its degree of freedom's axis and of length 1 (a hip's `fold`, a swing's size with no direction there, left out; the loops include it). On the model before ADR 0304 the same loops took 1-14 J |
| `step_in_turn` | the joints are applied in turn (ADR 0304): a light pelvis spinning at 6 rad/s about each axis against its still neighbours (the thighs flexed 100 degrees, limpness 0) gets, over what the springs push it with anyway, no more than 1.2 times what stops it; the model before ADR 0304 pushed it back with up to 9.8 rad/s |
| `light_joints` | the light joints (ADR 0301): neither wrist models an axial turn, and a hand turned 20 degrees about its long axis gets no push about it from the step; the anatomical ranges leave the wrist's deviation at the build's and stop the ankle's inversion and eversion at their soft ends |
| `step_reactions` | a joint's reaction stays on its own two bodies (ADR 0301): legs pushed past their range change the impulses on the legs and the pelvis only, a shoulder's on the upper arm, its clavicle and the chest only; the impulses add up to nothing; no body past the per-tick cap |
| `fingers_bind` | five fingers of three bones a hand; at angle 0 the chain is the bind pose exactly; flexing moves the fingertips towards the palm |
| `fingers_rest` | the four fingers' relaxed angles average Su 2005's at a neutral wrist (MCP 45, PIP 44.5, DIP 21.5); without gravity the fingers settle on their resting angles; wrist extension curls them by Su 2005's slopes; the limits hold |
| `fingers_gravity` | palm down they sag into flexion, palm up into extension, a few degrees |
| `fingers_contact` | a surface across a segment turns it out of the surface by about the right angle, either way |
| `switch_server` | `anatomy.lua` in the server realm with the game's API stubbed: while `mmdhl_realistic_ragdoll` is 0 there is no hook or timer and no impulse; at 1 the tick, the creation hook and the sweep, the clients told, the ragdoll pushed; a body's mass changed in place and the ragdoll planned again at the next sweep; back at 0 all gone |
| `switch_client` | the client realm: off, only the one-off start hook, which removes itself; on, fingers posed each frame, a hand the Finger Poser posed left alone, server ragdolls left to the server; off again, the hooks gone and every finger put back; this player's fingers setting off puts every finger back, on poses them again |
| `fingers_physical` | a ragdoll whose fingers the natives simulate (`hands.lua`'s `Holds`) gets no relaxed fingers while another does; the switch and each sweep ask `hands.lua` again |
| `rest` | a still ragdoll is watched and pushed for three windows, then every body put to sleep after four still windows; nothing applied while it sleeps; pushed again once woken; one with a body still turning, or one a player holds, never put to sleep; just let go, not put to sleep where it was held; still for four windows after, put to sleep |
| `limpness` | the neck's flexion let go inside its range at limpness 50% and 100%, as measured at 0%, whole beyond its end; slopes match the moments at every limpness; Riener & Edrich's knee let go at 60 degrees and still pushing back from 8 of hyperextension |
| `coupling` | a hip raised 70 degrees is pulled back much harder with the knee straight than bent 90 (the hamstrings); with the coupling at 0 the knee no longer matters |
| `edge_calf` | a calf over an edge (Linlong's calf and foot under GMod's gravity, the moments scaled to match) rests at 55-75 degrees of knee flexion with the thigh flat and 40-64 with the hip extended 15 at limpness 0, the modified Thomas test's 50 +- 12; limper hangs lower |
| `settings_step` | stiffness 0 and still: no impulse; legs 0: none on the legs' bodies and the arms' unchanged; more damping takes more of a swinging calf's swing |
| `rest_groups` | a hand still turning 12 degrees a half second does not keep a ragdoll awake, a calf sagging as slowly does; the rest setting off never puts it to sleep, on again does |
| `finger_curl` | curl 0 makes every joint straight within its limits; curl 150% curls at least as far as 100% |
| `no_palm` | a hand whose finger bones sit on one point, and one with no finger bones, give no palm: `A.Setup` returns nil with the reason, never an error; an intact rig still plans (the code validation of 2026-12-01, H1) |
| `heel` | a flat foot reads no heel, with its toe bone near the tip or at the ball (where the foot bone points 11 degrees further down); a heel of 25 reads 25 either way; within three degrees of flat reads flat; past the cap is held at it; a foot too steep to be one is not read; a toe bone behind the ankle or past the foot's tip, and a rig without foot hulls, are not read (with the reason); one foot misplaced or marked for review: the other foot's heel for both; two readings: the smaller; the plan's ankles read the heel as plantarflexion at the bind pose (ADR 0298) |
| `weights` | (the head, hands and feet keep the carrier's damping and at least its inertia per kilogram, ADR 0301) body weights on: every body gets its de Leva share of the ragdoll's own total mass, which stays the same, an inertia (a thigh turns far more easily about its length than across it) and the low body damping; the setting off puts each body's own mass and damping back; on again weighs again; the switch off puts them back (ADR 0298) |
| `rest_hanging` | with a body frozen (a ragdoll hanging from it) five still windows are not enough; six put it to sleep (ADR 0298) |
| `rest_together` | two ragdolls whose bodies list each other in their friction snapshots (`GetFrictionSnapshot`, `GetEntity` and `IsMoveable` stubbed per body): the lower one, still under one that moves, is not put to sleep alone and still gets its impulses; once both have come to rest they are put to sleep in the same tick and nothing is applied while they sleep; an awake prop on it keeps it awake until the prop sleeps, then it sleeps within `A.REST_EVERY` ticks; the world, a frozen body and a sleeping prop do not keep it awake; a ragdoll a player holds on it keeps both awake until it is let go and still, then both sleep (ADR 0416). Fails on `anatomy.lua` before ADR 0416 |
| `hard_limits` | every anatomical hard range holds SCMI's and is wider somewhere (`physics_profile.lua`'s `P.DEFAULTS`); a profile layered from nothing, and one with the player's own limit, pass `P.CheckPhysics` (which mirrors the native build's checks); the player's own limit wins and their other values stay; taking the layer off gives their profile back, and nothing of theirs an empty one; on the synthetic rig's legs the knee's z+ is flexion, the ankle's z+ plantarflexion, the hip's z+ extension and its y+ adduction on the left and abduction on the right (ADR 0299) |
| `spawn_physics` | a spawn's profile is the same table while the switch or `mmdhl_realistic_ragdoll_limits` is off; with both on a ragdoll's (or a spawn's without a role) gets the layer, the player's limit kept; NPCs and players keep theirs (ADR 0299) |
| `driver` | the joints act inside the physics step (ADR 0306), with `scripted_ents`, `ents.Create`, the driver's motion controller and the bodies' `WorldToLocalVector` stubbed: no class registered and no entity made while the switch is off; on, one driver per ragdoll whose controller takes the 18 bodies in order, deleted with the ragdoll, hidden, never sent or copied; the tick gives no impulse; one `A.Step` per physics step (the 18 bodies' calls); each body's acceleration times the step's time and its inertia equals, in its own frame, the impulse a game without entities gives the same ragdoll before the tick; a frozen body and a sleeping ragdoll get nothing; a step that fails returns nothing for every body, then the tick drops the ragdoll with one message and removes the driver; a driver removed by a cleanup is replaced by the sweep; `A.Untrack` and the switch off remove it; a driver nothing tracks (the file loaded again) is removed when the switch goes on. Fails on `anatomy.lua` before ADR 0306. The other scenarios' game makes no entity, so they check the impulses before each tick |
| `report` | `mmdhl_realistic_ragdoll_report` prints one line a ragdoll: the heel read from its feet, why a misplaced toe bone's feet read as flat, and the body weights; with the switch off, that no ragdoll is moved (ADR 0298) |

The spawn-profile scenario covers physical handoff for active Citizen and Combine NPCs as well as library ragdolls.
