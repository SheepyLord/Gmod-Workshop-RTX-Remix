# character_perf_scene.lua

Place a repeatable character scene in the courtyard on a clean, single-player `gm_construct`
test copy with Model Hotloader, a local imported model and the Physics Gun. Run through
[GMod MCP](../gmod_mcp/README.md) while the host holds the PoC lock. Never use a field install.

Load the script once per realm with `gmod_lua`. Use `gmod_convar` to hold the same lighting,
`ai_disabled 1` and a fixed nonzero `mmdhl_life_seed` in each run. Record the original values and
restore them after the run. Do not change motion budgets, physics, frame generation or quality
between measurements.

1. In the client run `return NLCharacterScene.stage("one")`. Record the returned camera.
2. On the server run `return NLCharacterScene.stage("one", {"01234567"})`, replacing the example
   with a local model's unique hexadecimal ID prefix of at least eight digits. The list cycles
   in order for larger scenes. The control scenes accept an empty table.
3. Poll `return NLCharacterScene.status()` on the server until `ready` or `error`. Check the
   actual character counts, roles and submitted poses before comparing two games. The fixture
   waits up to five seconds after the final spawn for every Life binding. It brings lifeless
   ragdolls to life before choosing Sleep. The server checks ownership and the current selection
   when available. Each entry in `requests` reports the action, whether it used the bound
   selection, the previous and resulting rest and the read-back acknowledgement. A refusal
   stops setup. The older protocol reports successful actions through the resulting rest alone.
4. For the action and crowd scenes call `NLCharacterScene.drive(start, seconds)` in both realms
   after arming the [timing probe](character_perf.lua.md) with the same future `SysTime` and duration.
   A stage accepts only one drive. A request delivered after its start is refused.
   After the window collect the server's `status()` again. `picks`, `releases`, `takes`,
   `returns` and `heldTicks` say whether the primary NPC responded. Divide `totalError`
   by `gripSamples` for mean distance in Source units from the selected point to the raw beam.
   The analogous `totalTargetError` and `targetSamples` use the controller's adjusted target.
   A missing sample count means no measurement.
5. Run `NLCharacterScene.close()` in both realms on success or failure. A Lua assertion,
   timeout, missing requested actor or failure to hold the target requires investigation.
   There is no separate process exit code.

| Scene | What changes |
| --- | --- |
| `empty` | Fixed camera and empty test area |
| `stock` | One stock citizen and a crate |
| `one` | One imported citizen at close range |
| `action` | The same setup with a timed Physics Gun lift and release |
| `six`, `twenty` | Wider view of a citizen and mixed groups of citizens, waking and sleeping ragdolls |
| `pile` | Six actors with two ragdolls released above lower ones |
| `removed` | Remove the fixture and return to the empty camera. Allow at least 36 simulation seconds for the Active controller to sleep |

The script takes over the test player's view and input while a scene is active, selects an existing
Physics Gun, and temporarily puts the player in noclip. The drive uses real client attack commands
only with that weapon. Each stage removes its own actors, including late spawn completions.
Close restores position, movement type, eye angles and the previous weapon if available. Normal
Hotloader spawns can leave undo entries, model usage history and warm caches in the test copy.
The fixture never imports a model, changes a quality setting or writes its own data files.
