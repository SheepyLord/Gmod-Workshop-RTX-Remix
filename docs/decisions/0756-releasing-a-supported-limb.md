# 0756. Release limbs from the pose that physics resolved

31 December 2026 UTC · Character movement and expression

## Observation

Stopping a reach partway could leave the hand working toward a target it had
never reached. A chosen heel motion could also move a leg that lay flat.
The active pull while held by one arm added an upward velocity to every
other part of the body. On the face, a replacement hit could drop the current
blink and clench before the next expression began.

## Decision

Take a single joint sample on a change of control. The existing solver supplies
the internal moments, damping, contact and gravity. Each shoulder, elbow, wrist,
hip and knee loses its own share of support. The start and duration depend on
its current rotation, relative spin, existing effort and contact. An elevated
bent knee can hesitate and yield. A flat resting leg needs no new movement.
The character cannot bank effort against a frozen or pinned limb. A strong
displacement spends the remaining support. A missing tracker gets only the
remainder of the original handoff window to acquire a pose.

An active pull uses the free limbs and trunk. Only the tool and actual support
can lift the body. An arm that is already busy cannot also start a brace.
Choose from the available gestures, preserving the hand on a wound where
possible. Allow rest, skip late gestures and keep the current stage deadlines.
The seven temperament profiles influence timing, gaze, movement economy and
facial emphasis. The voice and each kind of visual event have their own
random sequences on the actor.

The [fitted face](0617-voiced-mouth-shapes.md) keeps explicit styles and channel
choices. A new dynamic hit chooses a different supported pattern when possible.
An interrupted hit keeps its visible articulation through the next attack.
Reduced jaw travel on a still face-down ragdoll is an estimate from posture.
The contact solver does not measure individual lip vertices against the ground.

## Checks

[Generated movement fixtures](../../tools/tests/test_character_expression.py.md)
cover joint angles, contact, release, thaw, hand availability, seeded variation,
missed pulses and the fallback writer. The hotloader's native `life` test measures
lip vertices on an authored corrective and a sparse face, exercises explicit Off
and changes style during a held expression. A close-up game check must also
observe the actual limb settling against different supports.
