# 0779. Keep the landing window open after a copy or takeover

1 January 2027 UTC · Package only

## Observation

The [early settlement rule](0774-preserve-accepted-landing-injuries.md)
saved an accepted injury before a copy or change of control. It also
closed the group. In a generated fall a foot struck at 500 units/s and
the torso at 690 units/s 15 ms later. Copying between the contacts
reduced the original actor's injury from 51.76 points to 3.70.

## Decision

Keep the [45 ms contact window](0757-one-injury-per-landing.md) on the
original body. A copy retains the injury accepted at that moment.
Record each early decision before applying it so a recursive save cannot
apply it twice. A stronger contact can still win inside the original
window. The first matching game verdict retains its 20 ms tolerance
when a scheduled timer runs late.

For the same loose actor, update only this landing's contribution to
accumulated harm. Other injuries keep their normal decay. An explicit
game fall retains its accepted amount. With automatic crush reports, a
new controller may receive one request for the unpaid difference on its
own health scale. In the example it can receive 48.06 points on a
100-point scale. A veto, expired binding or ineligible controller cannot
increase the charge.

A controller can press a planted foot back into the floor during
takeover. Remember which joints have already touched each support until
the decision expires. On takeover exclude repeats of those pairs.
An ordinary copy leaves the ranking unchanged.

The [return test](0778-only-a-new-approach-can-cause-a-second-landing.md)
can identify a new flight before the previous timer runs. Preserve each
flight's verdict and timer. A report arriving after separation can
precede the next collision callback. Keep it separate until that
callback or a motion sample confirms the return. A copy can settle
several confirmed flights in order. Each gets at most one eligible
head decision and a successful faint stops the rolls.

## Checks

[The impact tests](../../tools/tests/test_character_impact.py.md)
exercise the foot and torso sequence, repeated copies, changes of health
owner, protection and vetoes, a repeat foot on the same or a different
support, and two flights within one timer interval. They also cover
both orders of a verdict and a physical callback, plus a copy between
them and an ordered pair of head impacts.
