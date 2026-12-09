# hotloader_active_harness.lua

Runs the Model Hotloader's Dynamic Active Ragdoll outside the game
([ADR 0303](../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md),
[ADR 0305](../../docs/decisions/0305-active-ragdolls-body-shapes-and-get-up.md),
[ADR 0307](../../docs/decisions/0307-active-ragdolls-walls-weapons-hands-and-varied-reactions.md)), under LuaJIT:
[`active_model.lua`](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/active_model.lua.md)'s arithmetic on a
made-up carrier, and [`active.lua`](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/active.lua.md) with the files it
includes ([`active_body.lua`](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/active_body.lua.md),
[`active_world.lua`](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/active_world.lua.md),
[`active_weapon.lua`](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/active_weapon.lua.md) and, as a client,
[`active_hands.lua`](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/active_hands.lua.md)) on a made-up game:
stubs of the API they use (console variables, hooks, timers, net messages, line traces and sweeps over a ground, a
wall and water a scenario sets, scripted entity classes, entities with physical bodies that can be woken, parked,
built as shadows or plain bodies and collided, weapons that are held, dropped and fired, finger bones that are
posed, players with a physics gun, damage as the game hands it round), a made-up hand of the Dynamic Ragdoll
Collision Joint's finger model, and a recorder in place of the engine's module `nldelirium`. The made-up game's dice
always roll one half. Its frames turn about the upright (`LocalToWorld`, `WorldToLocal`), an entity's bones turn
with it, and where a scenario says so (`w.keptBones`) they are kept for a tenth of a second where the entity was
when they were made, wherever it is put since, as the game's server keeps them. A sweep's filter is asked about
the wall a scenario sets; `w.steady(st)` runs the game's ticks until a steady body's picture is on its way back
(its NPC must have stood where it waits for a while first).

```
luajit tools/tests/hotloader_active_harness.lua <scenario> packages/model-hotloader/mmd_hotloader/lua/mmdhl
```

Prints `PASS <scenario>`; any failed check is a Lua error (exit code 1).
[`test_hotloader_active.py`](test_hotloader_active.py.md) runs every scenario. It reads the Lua files and writes
nothing.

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
| `switch` | On without the module (a word for the settings page, no error), on with the first or the second round's module (refused, said), on with it (sixteen hooks, the shapes' class, the clients told, the right-click entries, a standing body's feet kept where they stand), off (everything let go and closed), on again (the class made once); the client's entries, its wheel hook during a pull and its frame hook for the fingers, gone when off |
| `body_shapes` | `active_body.lua` by itself: the class, a rig's hulls, a set of 18 built four a tick as shadows and again as plain bodies, read, sent on or put in place, parked, what collides, what touches a shape (queued up to a cap), another owner, the end |
| `ragdoll` | A ragdoll brought to life: taken with its shapes, placed each tick awake with its motion and collisions off, its shapes read and sent, shot, down as the game's own ragdoll (agent freed, shapes parked, the floor not hurting), up again by the engine's motion from the pose it lies in (a fresh agent, the picture faded, a steadying hold), helped up by the chest when there is no motion, a hit or a failure during a get-up, killed by a head shot, let go at rest, put down, killed as it lay, removed, its place freed, the switch off |
| `wake_lying` | A ragdoll brought to life where it lies gets up at once (by the motion, or helped up); on a roof too; one in the air is the balance's |
| `npc` | A living NPC: only one spawned while the switch is on; taken on a hit with a body in its pose and shapes of its own, the hit reacted to with the NPC's own health, hits on the body passed on, its picture blended back to its animation (put back by its feet, for as long as the poses are apart, its body its own to the game's traces, to the pose it has where it will stand, read once where it waited though the made-up game keeps its bones, held still first when it was moved a moment ago, a hit on the way taking it out again), handed back with its drawn model and its shapes following its bones, at once with the blend at 0, killed (the body its corpse, its shapes the body's), put back for a dance without shapes, what is left alone, an add-on's refusal, removal, the switch off |
| `npc_shapes` | A living NPC that plays its animation: shapes for the nearest to a player and none out of range or with the setting at 0, a character short of a bone, a tap, a crate it walked into, a push hard enough (the engine takes it with what the props lost), impact damage once per meeting by the hardest touch and by the thing's own speed, a player who runs into it by the speed of the tick before, and who does not shove it |
| `npc_down` | A living NPC that goes down: its NPC kept under the body, hits on the lying body, the get-up by the motion and the way back to its animation, no place among the driven bodies (it tries again), a get-up that fails (stood where it lies), killed as it lay |
| `physgun` | The physics gun: a living character or a driven body pulled by the part the beam hit, the beam's end followed, the wheel, tied and untied, let go (the trigger, another weapon, a dead player), pulled out of its way back and out of a get-up, a lying body left to the gun, the punt, the setting off, a refusal, no place, the switch off |
| `faults` | The engine refusing an actor, a fault in a body, a step that fails, an error in a body's tick (that body let go, its NPC put back), a rig without hulls (driven without shapes, as in the first round) |
| `lift_model` | The third round's arithmetic: how far the engine's ground is raised under a living character (the gap under its sole and what the engine's feet settle, within the sole's height and one more), all of it upright and none lying, a step at a time; the lean for a character whose hips are ahead of its ankles; samples of the ground that began inside something take their neighbours' height, a ring a pass |
| `walls_model` | The bands the three rings of sweeps take; a wall as tiles (behind the surface, a skin proud of it, as wide as the neighbours show, down past the ground and up past the head), a wall that ends, a corner, a leaning wall, what is no wall; whether a part is about to meet a tile; a part's share of the body's weight and the damage of a meeting |
| `variety_model` | The engine's set of reactions for a shot by its weapon and for a weak character, the extra reactions by chance, a shock's seconds, the get-up wait, how near a shot passes, the staged fall's heading (in the world's own axes) and a drop beside a body |
| `transitions_model` | How far two poses are apart, the time a picture takes between them, the seconds a character stands steady after a hit, and `M.Decide` taking a character's own |
| `weapons_model` | A weapon's size by its class, how it is held or its length; what becomes of it at each event for each setting; a hit on the arm's line |
| `hands_model` | Two hand states in one number, the states for each phase and event, a joint's angle for a state, the ease |
| `lift` | In the game: the ground raised by the gap under a living character's soles from the first step, the sampled heights kept, none of it once the body lies and all of it again upright, the NPC put back where its box rests, a get-up from the ground itself, by the ankle for a rig without hulls, the engine told to lean as an animation leans (again every half second), none for a ragdoll |
| `walls` | Sweeps each way at each height, the tiles given to the engine before the first step, taken again after a while and sooner while it moves, kept when most sweeps begin inside something, cleared once; a loose prop no wall and the same prop frozen a wall; the ground three cells into a wall, and the wall itself with the setting off; what stands still |
| `glass` | What breaks; the shapes pass a pane and a weapon; a chest thrown at a pane hits it once by its weight and speed, again later, not by a lean, not with the setting at 0, harder with a higher one, not under a point of damage; a foot through a glass roof, and the ground sampled again |
| `variety` | A character's traits; shots answered by their weapon; a blow, a shock, fire and its end; the setting off; a long fall; shots that pass close (who is told, who is not, a burst, the setting's three values); a thing thrown; deep water and the shallows; over an edge the way it was pushed; a wait by its health, no get-up in deep water; a diver |
| `weapons` | A pistol on the body's hand, pointed at who hit it, fired only on its mark with the setting at 2, not at a friend or for ever; dropped at the third hit from the body's hand, fetched after the hand-back; kept and given back; a rifle at the first hit; always kept but by the dead; always dropped; an NPC that is to leave none; the body removed; a hit in the arm; the switch off |
| `hands` | The server's number for a living NPC (a rifle, a pistol, empty, a dancer) and for a body (just hit, a shock, burning, breaking a fall, down, where the collision joints have the fingers, the setting off); a client: in its state at once, eased to another, a body that starts where the NPC's fingers were and back, nothing far off, let go, a hand something else posed, no fingers, off |
| `driven` | The fourth round's driven body: the game's physics has the ragdoll (motion and collisions on, the game's gravity off, the engine's weights, no meeting of its own bodies), the bodies are read and led each tick and nothing is put in place, a get-up and the blend back are poses the bodies are led to, what a body meets hurts by the meeting, everything is put back when the engine lets go, and with the setting at 0 the body is placed as before |
| `lasting` | A character lingers by the hit and by what it has left with its hand on the wound; a hit limb stays weak and is told again; busy on the ground, staying down, resting and stirring; the physics gun on a driven body: the game holds the point aimed at on the beam's end, and taken on its feet the character keeps its balance (no spring, nothing of the engine's stopped), the point taken there no faster than a character on its feet is drawn, along the ground only, up and down being the engine's but for what the beam's end is raised or lowered beyond the band (from where the point was), and by the body over the hips when the hips were aimed at, standing or carried, the body held weighing a fifth of the character until the gun lets go (one body at a time, and not after the engine let go); a character standing as high as a living one stands is on its feet; off its feet for a moment (fallen, lifted; not in a takeover's first moment) it is carried and hangs, the hold's pace its own once the point has caught up with the beam's end; set down where it could stand it gets a fresh agent and keeps its balance again, twice at most; let go on its feet it stands, off them it breaks its fall; the body the gun has frozen by the other button, the held trigger not taking it again, freed by a reload; a body that dies in the hold and a limp one are told nothing; swimming in deep water and out of it |
| `proposals` | With the settings as they come the lightest hit hands a character to the engine (the flinch is off by default); with the flinch on, a light hit flinched off on the character's own animation, a burst and a harder hit taken over, nothing left turned; a running character's shapes ahead of its stale bones, not by a jump; the roll down ground that drops, once a fall; a brace before a vehicle, a living character handed over in time, the one beside the road left alone |
| `defaults` | ADR 0321: the flinch's first default (12), kept by the game in `server.vdf`, is moved to the new one (0) once per server, by two console commands; a value set after that, or one of the player's own, stays; a fresh game has the new default; a client moves nothing; and with the switch on, a game that kept 12 hands the lightest hit to the engine |
| `round5` | ADR 0325: the hit groups of the body parts (a collarbone is the chest); EEER's support functions, wound grab and velocity clamp wrapped while the switch is on (stand-ins that count what they are asked), EEER's as before for a ragdoll the engine does not have, waiting for a body it has; a waiting NPC's new face on its body, not a change too small to see, not every tick; a shot's group by the part its line meets as the model's hitboxes have it (an entity that cannot be asked by the part, a model without hitboxes generic, a collarbone without a hitbox the chest, a part with one its own), the limb it weakens the part it met, the nearest part where no line meets one; on the ground, badly hurt, a stir that ends in lying still (`injuredOnGround` and `pedalLegs` stopped, `bodyRelax` holding the pose) and the next stir after the gap; killed as the engine has it, EEER's death motion and stiffness marked done before add-ons are told and its clamp passing it by; let go, EEER's support for it going ahead; switched off, EEER's own functions back; without EEER nothing wrapped |
| `round6` | ADR 0330: the look's shares (a timid character's too), its times and the place away; the face's moods and weights (all between 0 and 1, blinks, none when dying); a soldier shot by a player looks at the player, told to the engine as its attacker before the shot's reaction (unarmed, at the player's eyes, its middle first) with the reaction's turns drawn for it, and told again where the player has gone; a pained face on the body with the NPC's where it has more; its eyes on the shooter in its eyes attachment's frame; the setting off: the NPC's face exactly and no eyes of its own; the look's end told; a citizen's look away (a turn of 60 to 120 degrees); a look at the wound alone (nothing told); a dying face, then the body left as it is |

The fourth round's scenarios ask for what they test (`game(realm, installed, {drive, linger, limbs, flinch, defaults, stored})`;
`stored`: the console variables' values the game kept from an earlier run, there before the Lua makes them):
the scenarios of the rounds before run with the body placed and with no lingering, hurt limbs or flinch, as they
were written.

`copies` ([ADR 0378](../../docs/decisions/0378-copies-of-what-the-active-ragdoll-has-are-the-games-own.md)) has the made-up
game's duplicator (its walk, which leaves out what may not be copied, and the table its EntitySaver makes, with the
Model Hotloader's native state) and GMod's `table.Copy`: with the switch off a copy is the body as it is; on, the body
that stands in for a hit citizen is copied as that citizen, the body the engine moves without gravity is copied loose
with its gravity (the body itself left as it is), the corpse it becomes is copied as itself, a ragdoll brought to life
is copied loose, and a living character's face morph, turned chest and eye target go into the copy as they were
before the face module wrote them while a morph and a bone another writer changed stay; switched off again, nothing
of a copy changes.

The harness also checks native stepping under a level beam, one impulse per stock pistol hit, live leg-contact transfers, suspended fatigue, exclusive physgun selection and camera lock, face ownership, and restoration when the feature releases a body.
