# 0765. Keep late cues with their character

31 December 2026 UTC · Character physics

## Observation

The actor's replicated fields and the reliable actions can arrive in either order.
An old hit could make a finished body look awake for a second. An index can also
belong to a different character by the time the event arrives. A client cannot
deduce the previous occupant of a slot from the current model.

## Decision

Reuse the counter in the accepted selection from [0751](0751-character-state-and-recovery.md).
It changes with the binding and with the accepted choice. The server stamps
an action once before selecting recipients. A newer selection takes precedence
over speculative presentation, including while a body hangs from a tool.

The client checks the [network string table](https://wiki.facepunch.com/gmod/util.NetworkStringToID)
when the first visible networked actor appears. If the server has
`MMDHL.LifeEpisode1`, the client sends zero and version 1 as two nibbles
on the existing request channel. The server
checks the [message length](https://wiki.facepunch.com/gmod/net.Receive) and
negotiates separately per player. No action, authority or actor ID comes
from that handshake. Sessions without it keep the previous message.

Only the negotiated event stream adds the 23-bit nonzero counter after each
event, at most 69 bytes for a full batch of 24. No state or voice bits were
repurposed. The receiver drops an older counter. A newer one can wait for
its own snapshot in the existing bounded first-contact queue. The same entity,
generation, asset and instance must still own the presentation within one second.
There is no new timer. A missing episode cannot revive or address another actor.

When an independent resting body is explicitly put down, release the reserved
controller immediately. A previous freeze keeps the affected physics object
fixed. Re-enabling the layer or its ragdoll switch restores a deliberately
ended body even if the gun still needs a controller for its grip.

Physics parts parked by the active controller still sample the airway.
A partially pinned body can lose air without starting a stroke. A statue
or a photograph with at least twelve fixed parts pauses that clock. Releasing
the pose neither charges the paused time nor refills the reserve.

## Checks

A branch overlay must stage the Hotloader binaries and policy without placing
their source patches in the game. Include the fluid add-on when looking for
deployed files. The [overlay test](../../tools/steam/tests/test_overlay.py.md)
checks both cases against the reader on a generated copy.

[Character state](../../tools/tests/test_character_state.py.md) covers the held
body, mixed peers, stale and early deliveries and both switches.
[Life](../../tools/tests/hotloader_life_harness.lua.md) compares a real restraint
with a controller that positions the same parts while Source motion is off.
