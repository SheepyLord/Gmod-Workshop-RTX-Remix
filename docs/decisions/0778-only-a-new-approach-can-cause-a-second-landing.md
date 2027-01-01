# 0778. A second landing needs a new approach

31 December 2026 UTC · Package only

## Observation

Four foot and shin contacts arrived during one fall. Life recorded 25.57
points of harm when Active took control on the following tick. The hips
were still descending at 601.63 units/s two ticks after first contact.
They then rebounded at 90.92 units/s. A floor trace reused the earlier
descent and charged Active another 24.19 points. There was no second
approach. Both decisions used the same actor record.

## Decision

Keep the [landing window](0757-one-injury-per-landing.md) and the
[ownership rule](0774-preserve-accepted-landing-injuries.md).
Check a velocity sample's eligibility before processing the next one.
A rebound cannot authorize a trace using the speed that preceded it.

For the first 240 ms after contact, a second injury requires separation
from the support followed by fresh closing motion of the body. Apply the
same limb speed allowance as the original landing. A physical collision
can supply that evidence before the controller samples again. A deliberate
release starts a fresh flight with no earlier velocity to reuse.

## Checks

[The impact tests](../../tools/tests/test_character_impact.py.md) replay
the measured reversal and cover a quiet recoil, a moving support, another
actor, actual returning contacts, a new trace and a second fall after
the interval expires.
