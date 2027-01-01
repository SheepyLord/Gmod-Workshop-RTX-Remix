# 0773. Leave room for the forearms in the generated standing pose

31 December 2026 UTC · Proposed · Dynamic Active Ragdoll

## Observation

A legal shoulder angle can put a forearm inside the torso. In a 50 Hz test
of the generated stance, both forearms overlapped the trunk even though
every arm joint was in range. The first motor command was only 0.12 m/s.
Within three ticks the game reported hand speeds near 13 m/s. Waiting
160 ms before enabling motion did not prevent the recoil. Releasing the
same pose without an active controller produced nearly 5 m/s in 45 ms.

The existing arm clearance for an NPC at takeover made room for both
forearms on this rig. The distance between the wrists increased from
33.2 to 38.8 cm. The largest early rendered hand movement fell from
17.0 cm to 2.9 mm per frame. This comparison isolated the cause in an
intentionally placed fixture. An ordinary unposed ragdoll on the same
rig moved up to 3.5 cm per rendered frame on activation.

## Decision

Fit clearance when generating the standing pose. The active body uses that
pose for its fitted skeleton, for renewal when helped to its feet and as
a fallback if it cannot read the returning NPC's animation. A fresh NPC
already has a separate check of its actual takeover pose.

Use the same convex hull checks and authored contact pairs as the existing
NPC fit. Only a forearm or hand overlapping its collision partner initiates
a search. Turn the whole chain about the shoulder, preserve the elbow and wrist
rotations, and test the shoulder's own limits. Refine the first clear interval
to within 0.0011 of lateral displacement per unit of arm length. Keep the
original target on missing geometry, unknown limits or no reachable solution.

The calculation stores at most two slopes per bind and adds no work to the
simulation loop. Existing physics poses, contact filters, grips, user settings
and motor limits are unchanged.

## Reusing a fit

Cache the body and bind together for each rig and contact policy. The three
fits are placed, driven with leg contacts, and driven with those contacts
off. Both leg solvers share the enabled fit. The incoming Source pose can
already be in contact before the next solver step. On three test carriers
both forearms reached into the thighs by 0.17 to 0.35 inches even with the
internal leg solver selected. Explicit pair exclusions stay in force.

Reject malformed collision policies before allocating either the agent
or a temporary NPC body. A supplied elbow range must fit in the bridge's
single-precision numbers. Use the ordinary fallback for an unknown range.
When coarse samples straddle a narrow shoulder interval, test the last
available point inside it. On a new NPC, only adjust the incoming arm
within its available range. A shoulder stop can leave an overlap. Keep
the actual collision and let the physical joint respond. Keep a live actor on its existing
body. On the next activation, including after sleep, select the current
policy before spawning the new agent. Shut down all variants together.

A coarse outward trial can exceed the shoulder's range while a smaller turn
already leaves room for the hand. Locate the legal boundary before rejecting
that interval. An incomplete range supplies no evidence for a wider stance.

## Collision geometry

The [fitter](../../packages/model-hotloader/source/mmdhl/native/fitter.cpp)
writes ordered polygons. A triangle-only check rejected every pelvis and
spine tested. That missed a forearm reaching 0.05 inches inside the pelvis
despite already clearing the thigh. Validate the whole ring, sum its oriented
areas for an outward plane and keep all perimeter edges, including the closing
edge. This preserves the same clearance target and shoulder limits.

## Checks

[The generated carrier cases](../../tools/tests/character_control.lua.md) exercise
the authored limits and contact pairs without game assets. For a game comparison
start with the fitted standing pose and record the initial placement, first
motor command, actual wrist speeds, joint angles and stationary foot motion.
Check normal NPC takeover and an independent body's return from the floor
separately. The startup comparison alone cannot establish recovery quality.
