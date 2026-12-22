# hotloader_physics_lod_harness.lua

Loads the Model Hotloader's shipped `mmdhl/physics_lod.lua` under LuaJIT with stubs for the camera, the player, the settings,
sight and the natives, moves one character of 36 bodies and checks which quality the natives are told.

Usage: `luajit tools/tests/hotloader_physics_lod_harness.lua <mmdhl/physics_lod.lua> <scenario>`.

| Scenario | What it checks |
|---|---|
| `near` | Near the player, and within `full` in view, everything is simulated and no bone is read |
| `far` | Farther away it gets less from the second frame on; a fast move or turn brings everything back for as long as it lasts and half a second |
| `leaving` | One that is thrown away from the player never gets less while it flies |
| `held` | The physics gun's beam brings everything back |
| `hidden` | Out of sight it stops after `hidden_seconds`, and a push wakes it at once |
| `off` | `mmdhl_lod_enabled 0` |

Prints `PASS <scenario>`; a failed check raises `FAIL <scenario>: <why>` (exit code 1). Writes no file.
