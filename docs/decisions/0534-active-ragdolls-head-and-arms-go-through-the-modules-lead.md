# 0534. Active ragdolls: head and arms of its own go through the module's lead, and a fall is drawn

- **Status** Accepted 2026-12-24, in the round "alive". The feature was off by default and not announced then; it is on by default since [0578](0578-the-dynamic-active-ragdoll-is-on-by-default.md).
- **Scope** The Model Hotloader's `mmdhl/active_acts.lua`, `active_drive.lua` and `active_model.lua`. Package only.
  Changes the look at whoever hit a character
  ([0330](0330-active-ragdolls-bent-elbows-a-level-head-a-look-and-a-face-of-its-own.md)).

## Context

- The engine holds head and arms itself and braces them against the chest. The neck's turn toward whoever hit it was
  written past the module; the chest kept the engine's half of it every tick. A character touched without any force
  walked 299 units, and at 66 ticks always fell.
- Every shot in a citizen's arm took it down, sixteen of sixteen.

## Decision

1. **What head and arms do of their own are motors of a second `Lead` in the same step**, which keeps joints whole and
   the body's thrust its own. For the arms the chest also gets the turn about its joint with the belly that takes the
   body's turn about its middle out again (an exact 3 by 3 solve, limited). The head needs none: what the engine asks
   of a turned head is mostly its joint putting itself right.
2. **Whether a hit takes a character down is drawn** from the share of health it took and what is left (`M.GivesWay`);
   a moment later its legs give, as the engine's own catch of a fall.
3. **A stagger of 130 to 175 units without a stand between ends the same way** (all who caught themselves offline had
   done so within 131), counted against the velocity of what is underfoot.
4. **What an arm misses by for long is taken off the places the engine is told.** At 66 ticks a gun came to rest 13 to
   20 degrees too high, outside the cone it fires in.
5. The setting "A hard push takes a character down" switches points 2 and 3 off.

## Consequences

- Characters keep their feet far more often: touched without any force one now walks 14 units at 120 ticks and 38 at
  66, and nobody loses their balance (offline). Hits, pushes and falls can be tuned by themselves.
- It costs some 25 microseconds a tick while a character looks at somebody, beside 500 to 900 for the engine's step.
