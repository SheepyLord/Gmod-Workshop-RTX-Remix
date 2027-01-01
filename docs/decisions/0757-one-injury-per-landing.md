# 0757. Resolve a character’s landing once

31 December 2026 UTC · Package only

## Problem

A physical ragdoll can produce a crush report for each limb that meets the floor.
Life also receives the sound system’s collision callback. A driven body can stop in
the controller’s sampled world before the game reports any contact.

The earlier [fall rule](0325-active-ragdolls-arms-at-rest-hands-that-close-hits-where-they-land-and-eeer.md)
used a fixed speed range. It could issue a second damage request for a stronger
contact. Moving supports and swinging limbs made the direction of contact important.

## Decision

Use a single server record shared by the current Life owner and active controller.
Measure pre-impact velocity at the contact on both shapes. The measured approach
speed controls injury. Sliding speed remains available for sound. A local hull
trace can confirm an abrupt stop when no physical contact was reported.

Collect 45 ms of contacts for the character, then use the most severe measured
one. A free rebound or throw can begin another landing. A new binding, a replacement
mind, handling or a newly selected state invalidates an obsolete request.
Independent hits, incoming props and the existing passive threshold retain their
own accounting.

Keep the old 460 and 860 Source unit/s reference speeds for an unbraced torso.
Use a curve with zero slope at the safe limit. Account for contact region, a
brace, a compliant material and a movable support. Water slows the body before
impact. A water entry by itself has no solid surface to trigger damage.

A matching fall already processed by the game supplies its verdict. Physical
crush notifications on a library ragdoll can authorize a single measured Life
injury. A veto prevents that injury. With no matching notification the server
makes one ordinary damage request. The current health owner must accept it.
Keep the thrower as attacker when known.

## Consequences

A confirmed hard landing can now contribute to the [mortality setting](0611-movement-and-damage.md)
of a living library ragdoll. Previously such falls affected its vigour only.
A host can set the impact multiplier or library mortality to zero. A selected
passive posture still spends no health on its own. A linked NPC retains the
game’s own health and death handling.

The [implementation guide](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/life_landing.lua.md)
describes the inputs and limits. [Regression cases](../../tools/tests/test_character_impact.py.md)
exercise actor ownership, invalid contacts and independent damage.
