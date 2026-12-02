# hotloader_active_harness.lua

Runs the Model Hotloader's Dynamic Active Ragdoll outside the game
([ADR 0303](../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md),
[ADR 0305](../../docs/decisions/0305-active-ragdolls-body-shapes-and-get-up.md)), under LuaJIT:
[`active_model.lua`](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/active_model.lua.md)'s arithmetic on a
made-up carrier, and [`active.lua`](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/active.lua.md) with
[`active_body.lua`](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/active_body.lua.md) on a made-up game:
stubs of the API they use (console variables, hooks, timers, net messages, traces, scripted entity classes,
entities with physical bodies that can be woken, parked, built as shadows or plain bodies and collided, players
with a physics gun, damage as the game hands it round) and a recorder in place of the engine's module `nldelirium`.

```
luajit tools/tests/hotloader_active_harness.lua <scenario> packages/model-hotloader/mmd_hotloader/lua/mmdhl
```

Prints `PASS <scenario>`; any failed check is a Lua error (exit code 1).
[`test_hotloader_active.py`](test_hotloader_active.py.md) runs every scenario. It reads the three Lua files and
writes nothing.

The bodies of a tick are served in the order of Lua's `pairs`, which changes from run to run: a check that asks
what the recorder was last told about one body asks for that body by its id (`w.lastOf`).

| Scenario | What it checks |
|---|---|
| `skeleton` | A rig laid out for the module (the 18 physical bones and those between them and the root, parents first), which bones give the fit a joint, and the rigs that are refused |
| `bind_stand_place` | The character's forward, left and up, the standing pose with hanging arms, the skeleton the engine's body is fitted to, a pose placed in the world, the facing read back from the hips, a pose between two |
| `soles` | The model's own ground from its foot hulls (and without them), and the steps by which the fit's ankles meet it |
| `soles_fitted` | In the game: the body is made again until its soles are the model's, the bodies tried before freed, the tries capped; the last body's weights are its shapes' |
| `damage` | Damage kinds, the engine's health figure, pushes and blasts |
| `ground` | The patch's corner on its grid and when a patch is stale |
| `decide` | When a body is handed back, lies down as the game's ragdoll, is on its feet after a get-up (by the engine's motion, or helped up by the chest), is let go, or stopped by a fault; nothing while it is pulled at or its picture goes back; and when a lying body gets up |
| `shapes_model` | Who carries shapes (the nearest few, with a margin for one that has them), what a prop lost to them (nothing for a prop that stood), impact damage (the examples of its comment), a player's run into a character, the body nearest a point |
| `off_is_inert` | With the switch off: no hook but the client's one-off read, no timer, message, call, menu entry, entity class or entity, the module not loaded; a character made, hurt and removed meets the game as it is without it; the defaults the user chose |
| `switch` | On without the module (a word for the settings page, no error), on with the first round's module (refused, said), on with it (fifteen hooks, the shapes' class, the clients told, the right-click entries), off (everything let go and closed), on again (the class made once); the client's entries and its wheel hook during a pull |
| `body_shapes` | `active_body.lua` by itself: the class, a rig's hulls, a set of 18 built four a tick as shadows and again as plain bodies, read, sent on or put in place, parked, what collides, what touches a shape (queued up to a cap), another owner, the end |
| `ragdoll` | A ragdoll brought to life: taken with its shapes, placed each tick awake with its motion and collisions off, its shapes read and sent, shot, down as the game's own ragdoll (agent freed, shapes parked, the floor not hurting), up again by the engine's motion from the pose it lies in (a fresh agent, the picture faded, a steadying hold), helped up by the chest when there is no motion, a hit or a failure during a get-up, killed by a head shot, let go at rest, put down, killed as it lay, removed, its place freed, the switch off |
| `wake_lying` | A ragdoll brought to life where it lies gets up at once (by the motion, or helped up); on a roof too; one in the air is the balance's |
| `npc` | A living NPC: only one spawned while the switch is on; taken on a hit with a body in its pose and shapes of its own, the hit reacted to with the NPC's own health, hits on the body passed on, its picture blended back to its animation (the hips aligned, a hit on the way taking it out again), handed back with its drawn model and its shapes following its bones, at once with the blend at 0, killed (the body its corpse, its shapes the body's), put back for a dance without shapes, what is left alone, an add-on's refusal, removal, the switch off |
| `npc_shapes` | A living NPC that plays its animation: shapes for the nearest to a player and none out of range or with the setting at 0, a character short of a bone, a tap, a crate it walked into, a push hard enough (the engine takes it with what the props lost), impact damage once per meeting by the hardest touch and by the thing's own speed, a player who runs into it by the speed of the tick before, and who does not shove it |
| `npc_down` | A living NPC that goes down: its NPC kept under the body, hits on the lying body, the get-up by the motion and the way back to its animation, no place among the driven bodies (it tries again), a get-up that fails (stood where it lies), killed as it lay |
| `physgun` | The physics gun: a living character or a driven body pulled by the part the beam hit, the beam's end followed, the wheel, tied and untied, let go (the trigger, another weapon, a dead player), pulled out of its way back and out of a get-up, a lying body left to the gun, the punt, the setting off, a refusal, no place, the switch off |
| `faults` | The engine refusing an actor, a fault in a body, a step that fails, an error in a body's tick (that body let go, its NPC put back), a rig without hulls (driven without shapes, as in the first round) |
