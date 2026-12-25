# 0587. Shoulder motion follows the chest and the ribs carry the breath

Accepted for the local Alive 5 build on 2026-12-25. Package only.

## Why

Anatomically possible arm poses can still fold a character mesh at the shoulder. Independent limits on three
axes could admit a straight overhead reach when a clavicle lifted at the same time. Breathing added a second
problem. A collarbone swing propagated through the entire length of the arm.

## Decision

The default carrier uses mirrored shoulder ranges. For cached carriers a damped spring measures the angle
between the upper arm and the downward direction of the chest. It starts above 95 degrees, applies an internal
torque to the two bodies and leaves sleeping, pinned and custom-controlled joints alone. The active reach
solver lowers the elbow before limiting an automatic reach to 110 degrees. The life controller checks the blended
target, so two otherwise reasonable gestures cannot add up to an overhead pose. These settings refine
[ADR 0532](0532-muscles-for-ragdolls-inside-the-dynamic-joints.md).

A quieter breath starts with the belly and ribs. The arm counters the collarbone's whole rotation. A resting
sleeve moves less on a short arm and tapers to zero movement at the elbow. The normal breath setting still
works from 0 to 200 percent. Pressure on the chest can move it separately.

## Consequences

Manual pulls and external collisions can take the arm past 110 degrees. The physics solver returns it gradually
without changing its position by force. Custom joint limits take priority. The motion tests include a fixed
torso, mirrored reaches, a resting hand and the same body at different tick rates.
See [the joint model](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/anatomy_model.lua.md).
