# hotloader_active_harness.lua

Runs the Model Hotloader's Dynamic Active Ragdoll outside the game
([ADR 0303](../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md)), under LuaJIT:
[`active_model.lua`](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/active_model.lua.md)'s arithmetic on a
made-up carrier, and [`active.lua`](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/active.lua.md) on a
made-up game: stubs of the API it uses (console variables, hooks, timers, net messages, traces, entities with 18
physical bodies, damage) and a recorder in place of the engine's module `nldelirium`.

```
luajit tools/tests/hotloader_active_harness.lua <scenario> packages/model-hotloader/mmd_hotloader/lua/mmdhl
```

Prints `PASS <scenario>`; any failed check is a Lua error (exit code 1).
[`test_hotloader_active.py`](test_hotloader_active.py.md) runs every scenario. It reads the two Lua files and
writes nothing.

| Scenario | What it checks |
|---|---|
| `skeleton` | A rig laid out for the module (the 18 physical bones and those between them and the root, parents first), which bones give the fit a joint, and the rigs that are refused |
| `bind_stand_place` | The character's forward, left and up, the standing pose with hanging arms, the skeleton the engine's body is fitted to, a pose placed in the world, the facing read back from the hips, a pose between two |
| `soles` | The model's own ground from its foot hulls (and without them), and the steps by which the fit's ankles meet it |
| `soles_fitted` | In the game: the body is made again until its soles are the model's, the bodies tried before freed, the tries capped |
| `damage` | Damage kinds, the engine's health figure, pushes and blasts |
| `ground` | The patch's corner on its grid and when a patch is stale |
| `decide` | When a body is handed back, helped up, on its feet, let go, or stopped by a fault |
| `off_is_inert` | With the switch off: no hook but the client's one-off read, no timer, message, call or menu entry, the module not loaded |
| `switch` | On without the module (a word for the settings page, no error), on with it (twelve hooks, the clients told, the right-click entries), off (everything let go and closed), on again |
| `ragdoll` | A ragdoll brought to life: taken, placed each tick with its motion off, shot, helped up with a fresh agent and the picture faded, killed by a head shot, let go at rest, put down, removed, its place freed |
| `npc` | A living NPC: taken on a hit with a body in its pose, the hit reacted to with the NPC's own health, hits on the body passed on, handed back steady with its drawn model, killed (the body its corpse), put back for a dance, what is left alone, an add-on's refusal, removal, the switch off |
| `faults` | The engine refusing an actor, a missing pose, a fault in a body, the module's `false, text` answers: the game is left as it was |
