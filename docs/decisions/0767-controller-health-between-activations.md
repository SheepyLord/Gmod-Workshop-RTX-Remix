# 0767. Keep controller health between activations

31 December 2026 · Package only

## Decision

Put down releases an independent ragdoll's balancing controller. The next
Stand keeps the remaining fraction of its Active health. The server uses
the current host maximum at each takeover. A character at 62 of 100 returns
at 124 of 200 after a host adjustment. A zero maximum disables Active
mortality and preserves the last finite reserve. An explicit full revival
or a new actor starts with the full configured amount.

Bind this small record to the entity, generation and asset. While at rest
it needs no timer, networking or native agent. The duplicator stores only
the asset and bounded health values, with a model fallback for carriers
whose asset is unavailable. Validate the modifier against the pasted
carrier and create an independent record. Reject invalid values, stale
assets, NPC stand-ins and corpses.

An accepted hit has one damage owner. NPC health remains with the game.
A hit on an active dummy can still show a reaction in Life. The dummy's
controller health pays for it, including the short interval before the
character registry observes the takeover. Loose-body damage and the
independent passive threshold retain their own rules.

When Life or its ragdoll class is disabled, a mortal controller hit stores
ordinary death. The layer stays disabled. If a spent controller remains
attached to a physics gun, restoring Life cannot revive it from an older
awake selection. A late terminal choice also stops an incompatible live
controller. The grip retains its normal release path.

With Life disabled, the existing authorized Active Bring to life action on
a released independent body can replace a saved ending. Commit that change
only after the new controller has been admitted. Preserve the actor's seed,
voice and temperament. A failed attempt or ordinary Wake cannot erase an
injury or silently start a new life.

## Checks

The [character state tests](../../tools/tests/test_character_state.py.md)
exercise the controller and Life in their server harnesses. They cover
release, admission failure, disabled mortality, copying, rebind, a death
while held and a late modifier. This extends [0751](0751-character-state-and-recovery.md).
