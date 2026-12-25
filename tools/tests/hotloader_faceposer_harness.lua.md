# hotloader_faceposer_harness.lua

The [test driver](test_hotloader_faceposer.py.md) starts this harness with the path to the Model Hotloader's
[Face Poser extension](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/faceposer.lua.md) and one scenario.
It loads the extension into separate simulated client and server environments. A simulated Sandbox tool sets the
selection, transfers the sliders and applies them after its one-second grace period.

| Scenario | Checks |
|---|---|
| `snapshot` | Single-player and multiplayer selection on living NPCs and ragdolls, one visible sample, delayed confirmation, flex scale and bounds, panel actions and the return to live motion |
| `mask` | The real life layer pauses only its face on living, driven, lying, fainted and dead characters and restores it on release |
| `copy` | Left-click transfer of overflow channels by name, ordinary tool behavior and invalid saved values |
| `invalid` | The complete message and current permission are checked before the first write |
| `stale` | Late or repeated packets, character changes and selection changes |
| `replay` | A replay cannot reset sliders and a selected ragdoll can be woken without losing the Resume button |
| `transfer` | Real actor and presentation modules transfer native and overflow weights to both kinds of corpses, including a late viewer, over seven flex scales |
| `limits` | A 64-channel baseline round-trips through three bounded strings. Extra, invalid and incomplete data are ignored |
| `fallback` | Older native modules, missing instances and lifeless characters |

Only in-memory fixtures are used. Success prints `PASS` and the scenario name. An assertion exits nonzero.

A confirmed snapshot watches only changed stock sliders for 250 milliseconds. The initial commands can
finish several frames apart. If a captured value reverts to the stored pose during that batch, the client can
repair the channel once before the stock tool reads it. Mouse and keyboard edits, other values, changing
targets, a replaced model, Reset and Resume cancel recovery. The lateSliders test also checks that the
temporary callbacks are removed.
