# 0751. Keep rest choices with the character

31 December 2026 · Package only

## Decision

Retain [the four public stages](0576-four-stages-from-life-to-death.md), the seven
packed states and the existing contact events. Explicit sleep, voluntary release
and a terminal choice belong to the server's existing actor. A temporary faint
stays in stage 1. Reversible Passive uses stage 3 without a deadline. A genuine
fatal hit can still start the ordinary final clock. Fully kill goes to stage 4
and cancels queued goals immediately. Only an independent library ragdoll can
take that command. A linked NPC keeps its game health and its normal death path.

A sleeping character can faint without losing the sleep choice. Assistance can
shorten a faint. Recovery waits for available support, a free airway and release
from restraints. Wake restores eligibility without granting strength or clearing
damage. The separate revival action resets injury, fatigue, air, pending motion
and both damage counters, while retaining the model, seed, voice and temperament.

A standing NPC that may be taken can use the existing temporary body directly
as a Source ragdoll. It occupies no balancing slot while resting. A held pivot
continues under its current owner. During a controller shutdown the resting NPC
still has a body and the normal damage and removal callbacks. No native agent
is required while waiting. The duplicator stores the original NPC once with
relative time and bounded scalar reserves in the existing Life modifier.

The accepted menu state travels in one additional integer per binding or
change. A bound request carries the actor's last selection. A stale click
cannot operate on another carrier or episode. Check ownership, property and
tool permissions on the target and on the linked NPC. Legacy unbound requests
can preview the harmless social cues. Keep full authority on the server.

## Injury

The game can veto an offered hit. Consume the [post-damage decision](https://wiki.facepunch.com/gmod/GM:PostEntityTakeDamage)
before applying nonfatal health and controller effects. A proxy forwards
damage to its linked NPC only after acceptance. Track the [NPC hit group](https://wiki.facepunch.com/gmod/GM:ScaleNPCDamage)
or a verified body trace for faint eligibility. A proximity estimate can
still position a flinch. It cannot authorize an automatic faint.

Each eligible nonfatal head hit compares an independent seeded draw in
`[0,1)` with `mmdhl_life_head_faint / 100`. The default is 15 percent.
Zero disables automatic head faints and 100 selects every eligible hit.
A single presentation cue can cover a volley without merging its separate
damage contributions. Changing a listener or visual style cannot advance
the decision stream. The character carries a slow ache from injury and
sustained load separately from posture, effort and health.

## Verification

The [state fixtures](../../tools/tests/test_character_state.py.md) compare a
15 percent stream at seed 7189 with and without extra cosmetic draws.
Both produced 1,520 selections in 10,000 eligible draws. Separate accepted
hits, duplicated callbacks, vetoes and fatal headshots cover the decision
order at zero and 100 percent.

Use the [Life fixtures](../../tools/tests/hotloader_life_harness.lua.md) and
[active fixtures](../../tools/tests/hotloader_active_harness.lua.md) for state,
veto and handoff checks. Verify physical support and menu behaviour in game.
