# 0771. Distinguish a brief active movement from a held joint

Proposed on 31 December 2026. Extends [0755](0755-posture-from-passive-joint-moments.md)
in the Model Hotloader.

## Evidence

A standing character's normal brush of the brow produced wrist deviation of 34.1 degrees,
a passive restoring moment of −18.47 N m and a pain contribution of 0.71 during lowering.
The hand had no grip, pin, external load or contact. The same rig's relaxed standing pose
measured zero wrist deviation. A separate get-up clip brought a shoulder to −94.49 degrees
of anatomical twist at 290 degrees per second. The carrier's three rotations at that instant
were still within their authored ranges.

The two measurements use different frames. Source limits three ordered rotations relative
to the bind pose. The passive solver measures swing and twist from anatomical neutral
and uses the hand's palm and thumb directions. Constraining an angle to the carrier's
range therefore cannot ensure that the passive moment is small.

## Decision

The arm overlay turns the shoulder and elbow. Its change of world spin reaches both the
forearm and the hand, so the wrist previously kept the underlying controller's relative
spin even while the arm was following a different target. For the hand brushing the brow
only, guide that residual spin toward a relaxed wrist through the lowering phase. Respect
the carrier's own wrist limits and the existing hand motor's speed, acceleration and strength.
Include the change in the existing whole-body angular momentum calculation. Release the
target with the gesture or when the arm becomes unavailable.

Keep the passive range and the measured moment. Defer new exposure on the driven arm
during a short brush of the brow and its lowering, on the head or trunk during an idle
look, and on the body during a valid get-up clip. The upper bounds are 2.6 seconds for
the arm, 1.8 seconds for idle tracking and the clip's own duration up to six seconds
for rising. The motion must be active at each observation. These windows are per joint,
and time in them earns no new exposure. Prior discomfort continues to decay.

A held, pinned, loaded or obstructed pose still counts. An unsupported free ragdoll,
the other side of a gesture and a prolonged hold keep the original bands. This leaves
the actual shoulder swing, coupled leg limits, host settings, muscle power and injury
decisions intact. The existing awareness checks remain in effect.

## Checks

[The posture harness](../../tools/tests/hotloader_anatomy_harness.lua.md) compares measured
wrist excursions, idle tracking and rising with held, obstructed and sustained poses.
[The active fixture](../../tools/tests/character_strain_active.lua.md) checks the actual motor
on both arms and at two simulation rates. The existing Active harness checks the net turn
about the body's centre and the maximum chest correction.
