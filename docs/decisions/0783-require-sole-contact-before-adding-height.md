# 0783. Require sole contact before adding height during a recovery step

1 January 2027 UTC · Proposed · Dynamic Active Ragdoll

## Observation

The hosted controller compensates when the game's floor holds the feet
above the engine's ground. It estimates the difference from the change
between the commanded and measured vertical foot velocities. A leg joint
can accelerate a swinging foot in the same direction.

During a 50 Hz test with a 19 N s sideways push, the game moved one foot
upward at 0.868 m/s after the engine requested 0.722 m/s upward. Neither
sole touched the stationary plate. The controller still increased the
height correction by 1.29 mm on that tick. In that run all 11.39 mm of
additional height came after the last physical contact. The original
decay is only 0.02 mm per tick.

## Decision

Use the [existing support samples](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/active_support.lua.md).
Only a free, balancing ragdoll using the internal leg solver and default
self-contact policy can qualify. Require 0.7 s quiet on the same flat,
stationary surface and 80 ms of continuous contact on both soles.
Either foot touching the floor then suffices. If both complete friction
snapshots report no floor contact and both sole rays show clearance above
that surface, the [drive](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/active_drive.lua.md)
passes false as the optional thirteenth argument to Sync. A hold, another
controller, a change of support or loss of reliable observations ends
the calibration.

The [bridge](../../delirium/native/README.md) skips just an increase in
the seating offset on that step. Keep the contact filter, calibrated
offset, normal decay and measured impulse feedback. An omitted argument,
nil or true preserves the previous calculation. Earlier modules ignore
the extra argument. No extra trace or force is required.

## Tests and limits

In a pilot with six pushes per setting on the affected carrier, median
unsupported height gain fell from 10.12 mm to zero. Median late sole
clearance fell from 21.40 to 10.69 mm, close to the roughly 12 mm
measured even during initial contact. The median share of ankle samples
meeting the original 20 mm stance criterion rose from 36% to 80%.
Peak pelvis displacement was 0.329 and 0.328 m. All stayed upright.
Only one of six corrected runs regained a physical plate contact before
the end of the 3.18 s window. The height criterion alone cannot establish
contact. The opposite push and the 15 ms controls did not trigger the veto.

The pilot used an optional signal on a stationary plate. On a second
carrier, one trial with 14 skipped increases travelled 0.396 m. Other
runs on that carrier travelled 0.033 to 0.074 m and skipped none.
This does not establish the same improvement on every recovery step.

The [Lua fixture](../../tools/tests/character_motion.lua.md) covers
eligibility, invalidation, one-foot support, unavailable observations
and a throw. The [jointed host](../../delirium/native/tests/hosted.rs)
exercises the compiled engine at 15 and 20 ms. It compares unchanged
callers with the explicit contact signal and checks that a foot's
upward impulse survives the veto.

A separate attempt to accelerate the decay during quiet standing
increased ankle slip in a 30-second control. Keep the normal decay.
