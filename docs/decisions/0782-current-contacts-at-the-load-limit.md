# 0782. Current contacts take precedence at the load limit

1 January 2027 UTC. Model Hotloader server.

[The shared sampler](0754-loads-and-brief-support.md) keeps short interruptions in a load
episode from restarting a character's effort. Twelve contacts from the previous sample could
fill the cache before any new observations were admitted. A body could start recovering
while a heavy object already rested on its chest.

## Decision

At the first capacity conflict in a sample, check the existing twelve entries once.
Retain contacts already observed and sleeping or fixed supports with matching anchors.
Other entries yield their slots. Their smoothing data remains available until collection
ends in case the same sources arrive later in the scan. Identify a scan independently
of its simulation time and [check physics handles](0776-contact-samples-survive-a-part-change.md)
before reusing a support.

A thirteenth simultaneous source blocks recovery. If all slots contain sleeping supports,
a standing player takes the lightest movable support's share of the current estimate.
If all are fixed, only the lightest support's weight is omitted. Preserve every fixed
joint restriction and keep the anchors for when the player steps away.

A recovery decision can follow ordinary maintenance in the same tick. The first recovery
check takes a fresh sample. Additional checks in the same tick share that result while the
representative remains valid. Ordinary sampling intervals and contact limits are unchanged.

## Checks

The [load fixtures](../../tools/tests/character_loads.lua.md) replace a harmless 6 kg total
with an 80 kg chest load. They also cover retired parts, simultaneous overflow, standing
players, sleeping supports and continuity of measured pressure.
[The Life fixture](../../tools/tests/character_loads_life.lua.md) checks that a new load
holds a fainted NPC down until the obstruction clears.
