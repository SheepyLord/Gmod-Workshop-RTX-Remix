# life_drown.lua

[Life](life.lua.md) loads this arithmetic in both realms after the model and its stages.
[ADR 0758](../../../../../docs/decisions/0758-water-support-and-breath.md) describes the
server's decisions. No hooks, timers, entities or files are created here.

## Calls and units

- `D.Step(m,now,dt,f)` advances a character using simulation seconds and the mouth, pressure,
  support and grip samples from [life_water.lua](life_water.lua.md). A paused step changes
  nothing. An existing exposure uses the elapsed time since the last sample even if the
  display or mood update ran less often. The very first wet observation charges at
  most one 0.12 second sample of a previously dry actor.
- `D.Work`, `D.Exert` and `D.Power` share one normalized `m.swim.reserve` across controller
  changes. A rate of 1 spends the reserve in 88 seconds. Load, steering, lift, righting and
  effort change that cost. Stable support with an open airway starts recovery after 1.5 seconds,
  then restores one full reserve in 36 seconds. An exhausted swimmer must recover 20% before
  making another attempt. `D.Lift` and `D.Ashore` give acceleration in game units per second
  squared for the plain controller. The caller scales every impulse by current power.
- `D.Lungs` returns the displaceable gas volume. `D.Pressed` spends a fraction of it on a contact,
  optionally deduplicated by contact identifier, and returns the amount spent and the amount
  available before the contact. `D.Chest` integrates external compression with a 0.20 second
  response and a 0.55 second release. The dry mechanical rebound takes about three seconds.
  It changes no health, awareness or breathable reserve.
- `D.Save(m,now)` and `D.Restore(m,data,now)` transfer bounded values and elapsed exposure.
  A restore retains no entity references, absolute timestamps or scheduled gestures.
  An older in-memory episode with only the gulp time keeps its original deadline and no air.
  A save without a lung volume gets a resting chest, and an empty one for somebody who drowned.
- `D.Pause(m,now)` advances the observation time of a fully frozen picture without
  spending its air or rescue window. A partial tool pose uses `D.Step` on the same
  clock as an ordinary character. Releasing the pose cannot charge that interval twice.

## Airway stages

`m.air` measures breathable reserve. `m.lungs.v` and `m.lungs.water` share a normalized
capacity that contracts under load. Dry access replenishes the breathable reserve over
several seconds. A splash cannot fill the lungs. A momentary clearance cannot empty them.
An open airway for 0.22 seconds confirms emergence. An explicit Wake during
immersion continues the current exposure with the remaining air.

`D.Stage` reports `hold`, then `struggle` below 45% air. The configured hold time defaults
to 15 seconds. Condition, activity and compression affect the duration. On depletion there
is one gulp and the character is `out`. A positive rescue window defaults to 30 seconds.
Zero leaves the character recoverable. A linked NPC's game damage may be vetoed.

Supported recovery progresses through `back`, with several coughs and gradual clearance.
Three valid Use actions can start the sequence sooner. A new immersion, grip or obstruction
interrupts it. Recovery preserves an explicit Sleep choice. An independent ragdoll whose
rescue window expires underwater reaches `gone`. Drowning can be disabled separately.

Bubbles consume real gas and spit consumes retained water. Sound and effect listeners
observe the events. They cannot alter timing or available volume.
