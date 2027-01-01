# 0772. Measure support translation over game ticks

31 December 2026 UTC · RTX package · Extends [0753](0753-balance-in-the-support-frame.md)

On a translating platform a planted actor could move ahead of the floor at 50 Hz.
The support test accepted 157 of 159 ticks. On a steady 16 in/s course the shadow
reported 7.49, 19.75 and 25.87 in/s in successive ticks. The physical plate's
displacement over those ticks averaged 16.00 in/s. Limiting each instantaneous
sample by the available friction biased the resulting command to 21.63 in/s.
Another moving path reported zero velocity during steady travel.

## Decision

When both feet support the actor on the same kinematic mover, compare the observed
horizontal displacement of its physics origin with its reported velocity there.
A difference above 1 cm/s while moving uses the mean translation over up to three
consecutive game ticks. At 50 Hz those ticks cover a full cycle of the observed
15 ms physics steps. Subtract the reported translation from each point velocity
and add the measured translation. Both soles retain their own rotational motion.

The history belongs to the current physics object and carrier. A missing sole,
object replacement, gap in samples, time-step change or teleport discards the bracket.
After the first observed movement the mean includes intervals of zero
displacement. Keep a true stationary contact on a rotating support. Only a
silent pair needs the entity's velocity. A friction snapshot with a retired
owner cannot stand in for a fresh probe of the floor.
The ordinary static path needs no history. A coherent mover keeps its current speed
through acceleration. The existing stance, slip, friction and acceleration limits
still apply. No change to the native clock or grip controller is required.

## Evidence

At 50 Hz the three tested carriers led the floor by 0.495 to 0.513 m in 3.18 s.
The same test at the usual 15 ms tick showed 0.013 to 0.025 m of final error.
One matched 50 Hz pilot isolated the translation choice on the same carrier.

| Input on a steady 16 in/s course | Mean stance speed relative to deck (m/s) | Final pelvis error (m) |
| --- | ---: | ---: |
| Last physics velocity | 0.160 | 0.503 |
| One tick of displacement | 0.120 | 0.046 |
| Exponential smoothing | 0.110 | 0.023 |
| Three ticks of displacement | 0.100 | 0.015 |
| Three ticks plus a quarter of the instantaneous deviation | 0.093 | 0.049 |

The last option increased peak body speed and more than tripled final error compared
with the three-tick mean. Small oscillations of the shadow itself remain measurable
at the soles. On the path reporting zero speed the three-tick pilot measured 0.016 m/s
and 0.016 m of error. The [motion fixture](../../tools/tests/character_motion.lua.md)
checks the correction and failure paths separately from the in-game measurements.
