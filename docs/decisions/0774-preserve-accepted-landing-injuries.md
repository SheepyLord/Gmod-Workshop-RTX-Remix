# 0774. Preserve accepted landing injuries across changes of owner

31 December 2026 UTC · Package only

## Problem

The [landing window](0757-one-injury-per-landing.md) groups contacts for
45 ms. The game can already have accepted the injury while the body waits
for its other limbs to arrive. A copy, a grip or a control change in that
interval could omit the injury or leave it to the next owner.

## Decision

Before saving the actor, changing its state or handing off a loose ragdoll,
settle a measured landing that already has the game’s positive verdict.
Check the original actor, body, generation, episode, surface and permissions.
Use the game’s accepted fall amount. For a group of physics crush reports,
use the measured injury once. Retire the pending decision before recording
harm so a fatal injury can safely save its own result.

The early path makes no additional damage request and leaves no delayed
contact or head reaction for a different state. An ordinary damage tick
still leaves the landing open for a stronger contact. A rejected report
or an unconfirmed measurement cannot authorize early injury.

A support that disappears before the callback can still have a recorded
velocity at impact. Use that sample when available. A disappearing
co-moving surface cannot turn into a stationary floor.

## Checks

[Generated landing tests](../../tools/tests/test_character_impact.py.md)
cover both arrival orders, immediate copies and state changes, restored
layers, grip transitions, takeover, vetoes and removal.
