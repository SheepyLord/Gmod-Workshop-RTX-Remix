# 0758. Water supports the body after the last stroke

Accepted 31 December 2026. Updates the swimming and rescue rules in
[0310](0310-active-ragdolls-a-driven-ragdoll-and-lasting-states.md) and
[0565](0565-ragdolls-can-drown.md). Applies to Model Hotloader characters.

## Observations

A horizontal 70 kg ragdoll released from rest on gm_construct displaced about 37.4 kg
at the material ratio of 1. Its chest reached the bed 615 units below the surface.
The scenery-only state skipped the lift adjustment. Applying it once during creation
also failed because the subsequent mass update reset the ratio. In an isolated trial,
refreshing it during mass fitting limited the greatest depth to 10.85 units, with the
chest settled 2.33 units below the surface after 20 seconds. No swimming was active.

[SetMass](https://wiki.facepunch.com/gmod/PhysObj:SetMass) recalculates the ratio.
[GetVolume](https://wiki.facepunch.com/gmod/PhysObj:GetVolume) returns cubic game units
and can lack a value for generated shapes. Availability of
[GetBuoyancyRatio](https://wiki.facepunch.com/gmod/PhysObj:GetBuoyancyRatio) depends
on the game branch.

## Decision

1. Source resolves immersion and drag on each simulated shape. A runner updates the
   displacement target from mass, volume, the existing float setting and current
   gravity ownership. Each physics object retains its prior ratio until release.
   An actor placed by the native engine alone still uses its water plane. Hair,
   clothing, surface effects and the renderer have no role in whole-body support.
2. Without a getter, leave the material ratio unchanged. Only a descending body gets
   an estimated shortfall relative to material ratio 1. An equivalent spherical
   segment gives the submerged fraction of each shape. Distribute the resulting
   impulse at the separate mass centres. Source handles drag and rotation.
   A speed taper limits upward motion. An unusual custom material can float
   differently on a branch where its ratio cannot be measured.
3. Both swimming controllers charge the same reserve in elapsed simulation time.
   Weaker strokes slow and finally stop. The same cutoff applies to steering, head
   lift, righting and the motor that pedals the legs. A real upward-facing support
   and a clear airway permit recovery after a pause. A brief grip or an exchange of
   controllers restores no energy.
4. One actor carries the breathable reserve, the mechanically displaceable gas,
   retained water and damped compression. The server samples the mouth independently
   of the renderer. Emergence takes sustained clearance. Underwater recoil cannot
   draw in gas. An added networked integer carries the airway bit and 15 steps of
   chest restriction, only on change. The original state and event widths stay intact.
5. Use on the chest can shorten the delay before recovery. Support must last through
   the coughs. Renewed immersion or a restraint interrupts recovery. An explicit
   Sleep returns to Sleep. A positive drowning deadline on a temporary carrier
   requests ordinary NPC damage once and respects a veto. Zero keeps rescue possible.

## Verification

[Generated fixtures](../../tools/tests/character_water.lua.md) check the drop model,
controller handoff, contact, recovery and branches without a ratio getter. In the
simulated handoff trial, final power ended at 78.73, 78.73 and 78.75 seconds at
33, 66 and 100 ticks per second. The simulated forces and timers are separate
from the in-game displacement measurements above.
