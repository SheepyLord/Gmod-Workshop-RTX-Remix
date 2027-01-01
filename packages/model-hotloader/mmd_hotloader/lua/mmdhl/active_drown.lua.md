# active_drown.lua

The Dynamic Active Ragdoll server loads this file from [sv_active.lua](sv_active.lua.md).
It observes the existing `MMDHLDrown(entity,stage,strength)` hook and the actor record.
[Life](life_drown.lua.md) owns exposure and the duration of recovery.

| Stage | Physical response |
|---|---|
| `hold`, `struggle` | In the shallows, reach a nearby support to lift the chest when strength permits. [Deep swimming](active_world.lua.md) draws on the same reserve. |
| `gulp`, `out` | Release active support. Remain down while unconscious, including during another immersion. |
| `back` | A permitted controller follows the cough times already chosen by Life. Manual sleep keeps the carrier at rest. |
| `gone` | An ordinary NPC drowning request belongs to the server. A prior attempt prevents a duplicate damage event. |
| No stage | Clear the temporary state and any interrupted cough. |

`Z.Wakes` retains the recovery fallback after Life is switched off, subject to manual
state and carrier restrictions. The script does not register independent timers or hooks.
The server calls `Z.Fights`, `Z.FaceOut` and `Z.Cough` during its own simulation.

Tests include `under_water` in [hotloader_active_harness.lua](../../../../../tools/tests/hotloader_active_harness.lua.md)
and the [water fixtures](../../../../../tools/tests/character_water.lua.md).
