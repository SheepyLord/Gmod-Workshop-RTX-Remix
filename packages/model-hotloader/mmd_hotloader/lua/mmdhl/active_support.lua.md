# active_support.lua

Moving platforms check the current and previous physics objects for
validity before comparing them. A replacement on the same entity starts a
fresh measurement. A brush with no physics shadow keeps its velocity path.
The two soles and the origin use the same motion source. A stationary
pivot on a rotating surface really has zero speed. After measured travel
starts, a stationary sample still counts toward the mean. A stale speed
cannot keep carrying someone after the floor stops. Nor can it start to:
a mover with the same place, turn and reported speed in the first two
samples stands still. A friction snapshot whose mover disappeared no
longer supports a foot.

The server includes this file through [active_drive.lua](active_drive.lua.md).
It registers `mmdhl.active.Support` with no hook, timer or client download.
The drive calls `Update(st, now, seen)` on a moving body. On a suspended body the native observation
array is optional. The only persistent data is on that actor and is discarded on release.
The functions return observations and decisions to the caller. There is no process exit status.

- `st.support.left` and `.right` describe the most recent sole samples. A [friction snapshot](https://wiki.facepunch.com/gmod/PhysObj:GetFrictionSnapshot)
  gives the receiver, friction, point and normal. With no suitable contact the fitted heel and toe query the
  floor independently. Missing hulls use ankle height. `loaded` requires current geometry as well as a
  short confidence ramp. Positions are in Source units, speeds in units per simulation second.
- `SeatContact` uses those same snapshots and rays on a free ragdoll with internal leg contacts.
  After 0.7 seconds quiet on one stationary flat receiver and 80 ms with both feet touching,
  either sole contact returns true. Two clear rays and no physical contact return false.
  The calibration retains the receiver's origin and orientation even during a step.
  Travel, a change of floor level or rotation invalidates it even when reported
  speed is zero. Measured contact points were 0.43 to 0.67 inches above the traced
  plate. The first ray can read up to 0.8 inches below the contact level. Later
  rays must stay within 0.1 inches of the traced floor.
  On a calibrated rigid prop a lifting foot can retain a contact point
  more than an inch above the surface. The prop's measured position and
  orientation and the sole rays establish the floor level during that step.
  Preserved contact still counts for seating. The two contact heights must
  agree within 0.25 inches during calibration and on the world, where
  separate stairs can have the same owner. A snapshot whose owner
  disappeared is incomplete even if the physics object is still valid.
  Missing or incomplete samples, moving supports and other controllers return nil.
  This check uses no additional trace. [ADR 0783](../../../../../docs/decisions/0783-require-sole-contact-before-adding-height.md)
  describes the recovery step that motivated it.
- `v` is the velocity of the support at the feet. `com`, `velocity` and the predicted `capture` point
  come from the measured 18 bodies when the full drive sample is available.
  `margin` is positive inside the supported area and absent when a prediction cannot be made.
- `Transport` gives the velocity of a moving support to the module's `Sync` for this step.
  Both feet must be loaded on the same receiver and moving slowly relative to the deck.
  On a `MOVETYPE_PUSH` receiver, the velocity at each sole retains the receiver's angular contribution.
  If reported translation differs from observed motion by over 1 cm/s, the host measures translation
  over up to three consecutive game ticks. Missing contact, a changed physics object, skipped ticks or
  a jump beyond the existing speed bound discard the history. [ADR 0772](../../../../../docs/decisions/0772-translation-over-game-ticks.md)
  records the measurements and the small remaining relative motion.
  The change is bounded by the measured friction and gravity. On a support it has just met, also after a
  missed sample, it begins with the share of the support's velocity the body already has.
  The host leaves loose props, held bodies
  and static stance to their existing physics. `Blocked` checks reachable foot space during a stagger.
  `Lost` calls for a fall after verified loss of both supports, including with the step limit disabled.
  Before that the loss marks the terrain patch. The next tick samples it again, however new it is.
- `Free(st,k)` checks whether limb 1 to 4 is available for a voluntary target.
  `Borne` estimates how much of the weight is already supported by feet and hands during a hold.
  Neither function applies forces.
- `Traction(st)` verifies a supported hand, foot, knee, elbow or trunk before a ground manoeuvre.
  It returns the height, tangential acceleration budget and frame of the supporting surface.
  On a host without friction snapshots the fallback checks the ground immediately below the pelvis.

See [the decision](../../../../../docs/decisions/0753-balance-in-the-support-frame.md)
and [the motion fixture](../../../../../tools/tests/character_motion.lua.md).
