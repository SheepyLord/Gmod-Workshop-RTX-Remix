# life_strain.lua

A living Model Hotloader ragdoll can feel a joint held at the end of its range.
[Life](life.lua.md) loads this file on the server. It defines `mmdhl.life.strain` and
`mmdhl.life.StrainReport(ent)`. There is no standalone command, timer or file output.

## Use

The server calls `strain.Update(p, now)` before the mind advances and on the existing
one-second turn for a fixed pose. `p` is the current actor and `now` is simulation time in
seconds. [Dynamic joints](anatomy.lua.md) provide passive resistance for the current
VPhysics transforms. A cached local load from [the burden model](life_burden.lua.md)
can reinforce resistance on that joint. A beam or load on its own adds no exposure.

The actor's `m.posture` holds `discomfort` and `pain` from 0 to 1, `child` (physics index),
`name`, `side` (`L`, `R` or empty for the trunk), `axis`, `duration`, `load` and
`recovering`. The mind combines this with independent injury and effort. The ordinary
strain of being carried still has its own signal. `strain.Finish` requests one reading
for the next turn. A brief look to the affected bone is eligible once when awareness,
existing attention and the player's expression controls allow it.

`strain.Check` drops an ineligible response before publication. Sleep, unconsciousness,
passive and terminal states produce no purposeful posture cue. The same carrier can
change controllers without losing its exposure. A replacement body or binding starts
with its own sample. Disabling the joints clears the contribution. No health, restraints,
physical velocity, strength or damage counters are written by this file.

## Short active movements

When the active controller moves a free joint it can cross the passive range
briefly. The observation still records the resolved axis, angle and resistance.
During the actual get-up clip, the brush of the brow and its return, or a brief
idle look, that movement can let an old ache fade without starting a new one.
The grace period ends with the motion or its time limit. A load on the joint,
a pin, a grip or an obstructed rise takes priority. The resting Source body
keeps its ordinary exposure even when it still has an active actor record.
See ADR 0771.

## Diagnostics

The developer readout calls `Life.StrainReport(ent)` on demand. The returned ASCII text
is at most 220 bytes. The range is a soft range in degrees. `M` is the scaled restoring
moment in N m, `K` its signed slope in N m per degree. `t` counts sustained seconds up to
60. A separate flexion range appears when a coupled joint's strongest axis is different.
The numeric pain and discomfort fields include the secondary region. `reason` describes the
selected joint alone. It reports `overstrain` only once that joint has passed the onset delay
and its own pain rounds to at least 0.01. Residual pain after release cannot establish a
new overstrain. A milder hold reads `onset` until its own discomfort rounds to at least 0.01,
then `awkward`. `mode` identifies the source or a face restriction. A closed readout performs
no formatting.

The observer follows the physical skeleton. Additional cosmetic bones in the Bone Pose
window have no passive joint model. If an underlying physical limb is strained while a
pose is held, only a free face can show it. A face capture, statue, missing mapping or
disabled feature remains untouched. See [ADR 0755](../../../../../docs/decisions/0755-posture-from-passive-joint-moments.md).
