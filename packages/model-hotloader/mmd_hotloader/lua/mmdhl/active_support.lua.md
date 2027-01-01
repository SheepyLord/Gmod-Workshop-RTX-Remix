# active_support.lua

The server includes this file through [active_drive.lua](active_drive.lua.md).
It registers `mmdhl.active.Support` with no hook, timer or client download.
The drive calls `Update(st, now, seen)` on a moving body. On a suspended body the native observation
array is optional. The only persistent data is on that actor and is discarded on release.
The functions return observations and decisions to the caller. There is no process exit status.

- `st.support.left` and `.right` describe the most recent sole samples. A [friction snapshot](https://wiki.facepunch.com/gmod/PhysObj:GetFrictionSnapshot)
  gives the receiver, friction, point and normal. With no suitable contact the fitted heel and toe query the
  floor independently. Missing hulls use ankle height. `loaded` requires current geometry as well as a
  short confidence ramp. Positions are in Source units, speeds in units per simulation second.
- `v` is the velocity of the support at the feet. `com`, `velocity` and the predicted `capture` point
  come from the measured 18 bodies when the full drive sample is available.
  `margin` is positive inside the supported area and absent when a prediction cannot be made.
- `Transport` gives the velocity of a moving support to the module's `Sync` for this step.
  Both feet must be loaded on the same receiver and moving slowly relative to the deck.
  The change is bounded by the measured friction and gravity. The host leaves loose props, held bodies
  and static stance to their existing physics. `Blocked` checks reachable foot space during a stagger.
  `Lost` calls for a fall after verified loss of both supports, including with the step limit disabled.
- `Free(st,k)` checks whether limb 1 to 4 is available for a voluntary target.
  `Borne` estimates how much of the weight is already supported by feet and hands during a hold.
  Neither function applies forces.
- `Traction(st)` verifies a supported hand, foot, knee, elbow or trunk before a ground manoeuvre.
  It returns the height, tangential acceleration budget and frame of the supporting surface.
  On a host without friction snapshots the fallback checks the ground immediately below the pelvis.

See [the decision](../../../../../docs/decisions/0753-balance-in-the-support-frame.md)
and [the motion fixture](../../../../../tools/tests/character_motion.lua.md).
