# 0755. Posture discomfort follows passive joint resistance

Proposed on 31 December 2026 for Model Hotloader. This extends
[the joint solver](0306-ragdoll-joints-inside-the-physics-step.md) and
[Life's ragdoll muscles](0532-muscles-for-ragdolls-inside-the-dynamic-joints.md).

## Observation

A lifted body already feels effort. A forearm resting against a stop can have high
resistance with no movement or grip. A physics callback alone misses a sleeping
ragdoll and every carrier the active controller drives.

Use the same angle and passive moment calculation on all three paths. Life asks
for one reading near its next turn. When the physics driver runs it records the
strongest resisting axis of each joint before the muscles, velocity and damping
can enter the calculation. An active, pinned or missed body can supply the same
values from its resolved orientations. A settled sleeping pose remains valid
until a wake, touch, edit or change in the solver inputs.

The soft end of a coupled tissue is where its exponential reaches the solver's
own end moment. Holding the neighbouring angles fixed gives the current end in
degrees as `(log(end moment) - neighbouring exponent) / own coefficient`.
The restoring moment and slope are measured against that tissue's end values.
The normalized ratios cancel the common body and gravity scale. The readout shows
the scaled values. Stiffness, regional strength, limpness and coupling retain
their meanings. The extra hip fold spring allows an ordinary seated bend and a
straight knee or elbow needs actual hyperextension to count at the straight end.

## Exposure and response

Use elapsed simulation seconds per joint. A score of 0.68 begins exposure and a
fall below 0.51 ends it. Pain begins at 1.38 and releases below 1.16. These are
gameplay thresholds. Brief excursions remain quiet. Sustained local pressure
can amplify an existing resistance by up to 62 percent. A change of direction
starts a fresh onset. Recovery follows the host's existing duration control.

Take one dominant joint per limb or trunk, then the strongest of those plus a
diminishing share of a second region. This avoids counting the same tissue from
both ends. Feed the result into the existing discomfort, pain, breath and facial
channels. A short glance can locate the affected limb. It carries a bone target
that the physical neck drive ignores. There is no hit, direct sound, damage or
new physical force.

Only an aware actor can respond. A frozen or manually posed ragdoll may use its
free face through the existing posed body kind with eyes reserved. A manual face
or a statue keeps every channel. Only mapped physical joints count, so changing
a cosmetic accessory in Bone Pose cannot cause pain. A controller transfer drops
the look while the current carrier retains its exposure. A new binding starts
fresh. The existing Life timer and wire fields suffice.

## Checks

The [generated rig harness](../../tools/tests/hotloader_anatomy_harness.lua.md)
covers coupled end ranges, mirroring, ordinary motion, local loads, elapsed time,
release, a sleeping root, tool locks and a controller transfer. It also reproduces
the case where a surviving muscle request tries to wake a frozen physics object.
Mass changes during a grip preserve current buoyancy where the engine reports it.
The harness measures the simulation model. Visible expression and contact still
need a check with the actual carrier in game.
