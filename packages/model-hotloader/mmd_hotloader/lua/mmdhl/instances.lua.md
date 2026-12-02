# instances.lua

The client uses this module to attach, transfer and release native presentations
and to synchronize expressions and manual bone poses. A released instance drops
its reusable capture matrices and visibility state. The next instance on that
entity starts with fresh state. Each presentation reads the current flex scale
and weights, including expressions inherited by a player-model copy.

`mmdhl.TransferPresentation` hands a drawn model's world from one entity to another: a dead actor's to its corpse,
and, for the Dynamic Active Ragdoll ([ADR 0303](../../../../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md)),
a living NPC's to the body that stands in for it and back. An entity that gets a world this way is no longer marked
as one that gave its world away: should it lose this one, it makes its own again.
