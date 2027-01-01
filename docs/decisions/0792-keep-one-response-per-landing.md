# 0792. Keep one response per landing

1 January 2027 UTC · Proposed · Life and Active

## The third contact

A copy can preserve the first amount in a
[landing group](0789-settle-each-approved-landing-once.md) before a
harder contact. The controller still has to decide what to do with
the next limb after that. A single mutable report allowed a late
foot to erase the chest's approved amount and could tell the nearby
characters about the same landing again.

On a loose test body the game accepted 12 points for a foot, 23 for
the chest, then 9 for the other foot. The copy taken after the first
contact kept 12. The original ended up at 12 too. Increasing the
third amount to 35 gave the correct total but sent two landing events.

## Decision

Compare explicit verdicts for the same landing before replacing a
report. Preserve the strongest approved amount with the actor that
caused it. A refusal on a higher-ranked contact still governs that
contact. Keep prior credit and the first response separate. A larger
approved injury can increase the total after the character reacted.
When a copy settled the first part silently, a later increase can still
give the first response.

The [return check](0778-only-a-new-approach-can-cause-a-second-landing.md)
still requires a new approach. Upward pelvis motion by itself is
ambiguous. Keep at most one provisional response on the existing
contact timer while waiting for evidence of another flight. Check the
original owner and episode again before delivery. A real second fall
can pay separately. A later report after the timer closes cannot change
the previous charge.

If a limb still swings into the same face of the support while the
torso is moving away, leave local contact sound available. Avoid an
extra whole-body landing and witness notification for that same open
contact. An unrelated wall or another support keeps its own response.

See the [contact cases](../../tools/tests/character_impact.lua.md) and
[Life tests](../../tools/tests/character_state_life.lua.md). These changes
use the existing 45 ms group, Life messages and timer.
