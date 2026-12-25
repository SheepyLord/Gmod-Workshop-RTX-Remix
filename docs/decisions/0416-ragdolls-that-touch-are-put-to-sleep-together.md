# 0416: Ragdolls that touch are put to sleep together

- Status: Accepted 2026-12-17: built on the branch `claude/ragdoll-twitch-eda48d` and merged into `main` on 2026-12-17 at the user's word. The user's report of 2026-12-17.
- Amended by: [ADR 0532](0532-muscles-for-ragdolls-inside-the-dynamic-joints.md): a ragdoll whose muscles hold a pose
  that has stood for 1.2 s counts as at rest (2026-12-24).
- Package only: the Model Hotloader's Lua (`anatomy.lua`). Changes how the rest of
  [ADR 0295](0295-realistic-ragdoll-joints.md) ("Freeze ragdolls that have stopped", `mmdhl_realistic_ragdoll_sleep`,
  on by default; its windows and limits from [ADR 0296](0296-realistic-ragdoll-settings-and-rest.md),
  [ADR 0298](0298-dynamic-ragdoll-collision-joints.md) and [ADR 0301](0301-a-ragdoll-joint-pulls-only-its-own-bodies.md))
  puts a ragdoll to sleep. The joints and their step ([ADR 0304](0304-passive-ragdoll-joints.md),
  [ADR 0306](0306-ragdoll-joints-inside-the-physics-step.md)) are unchanged.
- Report: [realistic-ragdoll-report.md](../handover/realistic-ragdoll-report.md), "Stacked ragdolls that kicked each
  other awake"; facts in [RESEARCH.md](../RESEARCH.md), "PhysObj:Sleep on one of two touching ragdolls".

## Context

The user, 2026-12-17: "Investigate a physics stability issue, when real ragdoll parameter physics is on, two stacked
ragdoll without external force could have themselves produce a twitch every 1-3 seconds and thus can never come to
rest."

Reproduced in the PoC with the published package (`0.0.0-dev.20261217040340+6828d275`): two of the Hotloader's own
character, one laid on its back, the other dropped onto it from 60 units, every body of both recorded each server tick
for 30 s with the joints' own state and every collision callback (run 44 of the report, one launch):

| Settings | Twitches (lower / upper) | Between twitches | Both asleep |
|---|---|---|---|
| Defaults (freeze on), first stack | 5 / 0 | 1.2-4.8 s | at 22 s |
| Defaults, second stack | 7 / 11 | 2.2-4.2 s | never |
| The user's settings of 2026-12-06 (body weights, anatomical ranges, limpness 50) | 10 / 10 | 2.2-3.2 s | never |
| Body weights alone | 0 / 0 | | 4.4 s, by the engine before the rest rule |
| Freeze off | 0 / 0 | | not within 30 s |
| Joints off | 0 / 0 | | 6.3 s |
| One ragdoll alone on its back | 0 | | 3.2 s |

A twitch is a body faster than 45 degrees a second after at least 0.4 s below 12.

- **Every twitch began at a sleep call.** 39 of the 43 started within 0.04 s of the rest rule's `PhysObj:Sleep` on one
  of the two ragdolls; the other four were a ragdoll still moving after an earlier one. The rule made 32 sleep calls,
  each while the other ragdoll lay awake against the one it put to sleep, and 31 did not hold: the engine woke the
  ragdoll in its next step, 25 to 66 collision callbacks fired within 0.1 s, and the fastest body of the one put to
  sleep went to 126-3,600 degrees a second, of the other to 55-555. One held: the other ragdoll lay still then, settled
  with its joints off, as it did at nine of the calls that did not.
- **It is the engine's answer to the sleep call, not the joints'.** In run 45 the rest rule was kept out (the joints
  off, or "Freeze ragdolls that have stopped" off) and the sleep called by hand on a stacked pair: on one of them while
  the other was awake, with the joints off (plain Source ragdolls) its fastest body went from 18 to 535 degrees a second
  and it was awake again within a second, and the pair did not rest again in the 9 s left (left alone, such a pair
  slept at 6.3 s); with the joints on, twice the same (the slept ragdoll to 149 and 204 degrees a second, the other to
  240 and 228, both awake again within a second). On both of them in one call: both asleep at once, no collision
  callback, still asleep at the end, four times out of four (once with the joints off, three times on).
- **The cycle.** A kicked ragdoll moves, so its rest count starts again; two seconds of stillness later (four
  half-second windows) the rule puts it to sleep while the other is awake, which kicks both again. A ragdoll on its
  own touches only the world, which wakes nothing, so it rests.
- **Why the earlier stacked runs passed.** Every stacked run since ADR 0304 (runs 30-43 of the report) had "Freeze
  ragdolls that have stopped" off, where the rule calls no sleep; with the freeze on only single ragdolls were measured.
  Round one's run 11 (ADR 0295) had seen a ragdoll dropped onto another not rest within 10 s. Not a regression: the sleep
  call is round one's, and nothing in the rest rule changed since ADR 0301.

## Decision

1. **A ragdoll that has come to rest is put to sleep only together with what it touches** (`A.RestTogether`). The
   rest test is unchanged (four still windows, six while a body is frozen, ADR 0301's limits). Then the ragdoll's bodies'
   friction snapshots (`PhysObj:GetFrictionSnapshot`) are followed to every tracked ragdoll it touches, directly or
   through others. If each of them has come to rest too, and nothing else that is awake and can move touches any of them,
   all of them are put to sleep in the same tick. The world, frozen bodies and sleeping bodies do not count; a ragdoll a
   player holds never has come to rest.
2. **While it waits its joints stay on**, as before it came to rest, and it is checked again every `A.REST_EVERY` (6)
   ticks, so a ragdoll that waits a long time (on a prop that keeps moving) costs at most one check a tenth of a second.
3. **Nothing else changes.** A ragdoll touching only the world, frozen or sleeping bodies is put to sleep at the same
   moment as before. A ragdoll put to sleep and woken again without moving still gets nothing applied until it moves
   (ADR 0295's rule). The freeze stays the player's setting, on by default.

## Consequences

- **Measured in the PoC, run 46**: one launch, the branch's `anatomy.lua` loaded over the package's, the shipped rest
  put back for the "before" cases by a scratch switch that makes the sleep call alone at once, as the module before
  this decision does; stacks as in run 44, 30 s each:

  | Stack | Before: twitches (lower + upper), both asleep | After: twitches, both asleep |
  |---|---|---|
  | Defaults, first | 11 + 0 (the upper one put to sleep and kicked awake 11 times, every 2.1 s), never | 0, at 4.2 s |
  | Defaults, second | 1 + 1, at 8.7 s | 0, at 4.5 s |
  | Defaults, third | | 0, at 5.8 s |
  | The user's settings of 2026-12-06, first | 9 + 9, never | 0, at 5.1 s |
  | The user's settings, second | 6 + 5, at 18.1 s | 0, at 4.1 s |
  | The user's settings, third | | 0, at 4.2 s |

  After the decision every pair was put to sleep by one call per ragdoll, in the tick the second of them came to rest;
  the first had waited 0.02 to 1.8 s with its joints on. Neither moved again (0.00 units in the last 15 s). Before it,
  35 sleep calls were made with the other ragdoll awake and none held (the kicks up to 6,700 degrees a second).
- **A ragdoll on its own rests as before** (run 46, the branch): on its back asleep at 3.7 s (put to sleep by the engine
  first), dropped from 60 units at 6.6 s (by the rest rule), on its back with the freeze off at 4.9 s (by the engine);
  none moved afterwards (0.00-0.04 units net in the last 15 s), as with ADR 0306.
- **Cost:** while a ragdoll that has come to rest waits, 18 friction snapshots every 6 ticks; not measured in the game.
  A ragdoll on its own takes one check, the tick it comes to rest.
- **Tests:** [`test_hotloader_anatomy.py`](../../tools/tests/test_hotloader_anatomy.py.md), thirty-six LuaJIT
  scenarios; `rest_together` is new and fails on the module before this decision (the lower ragdoll put to sleep alone
  under one that moves): a ragdoll at rest under a moving one waits with its joints on; both are put to sleep in one tick
  once both have come to rest; an awake prop keeps it awake until the prop sleeps; the world, frozen and sleeping bodies
  do not; a ragdoll a player holds keeps the one under it awake until it is let go and still.
- **Not covered:** multiplayer; characters other than the Hotloader's own; three or more ragdolls in a pile (the
  grouping follows contacts through any number, measured with two); client-side corpses (they keep the impulses before
  each tick and the same rule). A ragdoll lying on a prop that never sleeps (one a player keeps moving) is not put to
  sleep by the rule while it lasts; its joints stay on, as with the freeze off.

## Alternatives not taken

- **The freeze off by default.** Without it a ragdoll is put to sleep only by the engine, which the joints inside the
  physics step allow (ADR 0306), but a ragdoll whose foot keeps fluttering never rests (run 44's freeze-off pair was
  awake after 30 s), and the freeze is a setting the user has on.
- **No sleep call: stop the joints at rest and let the engine put the ragdoll to sleep.** A limb the joints hold at the
  end of its range would sag when they stop, and the sag would restart the joints.
- **Put the touching ragdoll to sleep with it even if it still moves.** It would freeze a ragdoll in motion, which the
  user called unnatural (ADR 0304).
- **Any awake body counts, ragdolls included, with no group.** Two stacked ragdolls would each wait for the other to
  sleep first and the rule would never put either to sleep.
