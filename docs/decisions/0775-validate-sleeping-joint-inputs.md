# 0775. Validate the physics objects behind a sleeping pose

Proposed on 31 December 2026. Extends [0755](0755-posture-from-passive-joint-moments.md).

A sleeping root and an unchanged body count can outlive one of the physics objects.
A generated carrier with a raised left thigh kept reporting 0.83 posture pain five
seconds after the thigh became invalid. The next manual edit exposed the missing body.

Remember the body indices contributing resistance when a pose enters the sleep cache.
Include the ancestors of the joint and, for a leg, the full chain because the hip, knee
and ankle share elastic elements. On each existing Life turn, require these slots to
still hold the same valid objects. Validate both handles before comparing them.

If a slot is missing or has changed, discard the reading. Keep the affected indices
so retries can reject the incomplete mapping before reading angles. Life clears the
posture contribution and retains other injury. A trusted pose can begin a new exposure.
An undisturbed neutral sleeper needs no additional slot checks, timer, force or pose solve.

The [generated fixture](../../tools/tests/hotloader_anatomy_harness.lua.md) covers a retired
child, a missing parent, a missing coupled neighbour and replacement of a slot while
the old object is valid or retired.
