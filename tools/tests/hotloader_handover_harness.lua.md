# hotloader_handover_harness.lua

Server removals deliver the ordinary client `EntityRemoved` notification
and the entity's named callbacks. The watchdog cases use the public
presentation release function to model loss while the owner is still alive.

Who shows a character while its NPC and the body that stands in for it (the Dynamic Active Ragdoll) change places: the shipped
client side of the Model Hotloader, `mmdhl/instances.lua` whole and out of `mmdhl/carrier.lua` the rules of who is shown and
whose world is let go, on a made-up game. That one knows what the server has of an entity, what this client was last sent of
it, when it goes out of its sight and when it is gone; the natives' worlds are counted, and one that is destroyed twice or
handed on after its end is an error.

Usage: `luajit tools/tests/hotloader_handover_harness.lua <scenario> <the add-on's lua/mmdhl folder> [deaf|hears|mixed] [seed]`.
Of an entity that is not sent a client may hear nothing more (`deaf`) or its networked values all the same (`hears`); `mixed`
draws it for each. Prints `PASS <scenario>`; a failed check raises `FAIL <why>` (exit code 1). Writes no file.

| Scenario | What it shows |
|---|---|
| `in_sight` | NPC, body and NPC again, three times: one world, drawn in every frame |
| `out_of_sight` | Itself again round the corner, its body removed before this player saw it: drawn as soon as it is in sight |
| `world_let_go` | Its body lay out of sight for so long that its world was let go: drawn all the same when it is itself again |
| `other_physics` | A body with another physics model but the same bones shows the same world, one with other bones has its own |
| `hidden_far_off` | Another add-on's list of what is hidden when it is far off: whoever is ours is taken off it before the picture, by that add-on's own function, once; the game's own ragdoll stays on it; with `mmdhl_keep_drawn` 0 ours too |
| `its_own_pose` | A body whose pose has not come yet is not drawn: its NPC, or its dead one, keeps the world until it has, 0.15 s at most |
| `some_frames_apart` | The end of the body is heard up to ten frames before the NPC is shown again: its world waits for the NPC, and no other is made; one that nobody comes back for goes |
| `killed` | A corpse takes the dead one's world at once; nobody stands up out of it |
| `plain_death` | One dies whom no body ever stood in for: the corpse, the game's own on this computer or the server's, has its world while the dead one is still shown, and no other world is made |
| `wrong_name` | An old corpse whose dead one's entity number a living NPC has now takes nothing from it: it names another life |
| `watched` | The watch of `mmdhl/seen.lua`: whatever goes wrong with the marks (thought not to be sent, given away to a stranger, told to wait for ever, a body without a picture), whoever is alive, sent and hidden by nobody is drawn again within half a second, said once; nobody whom the server hides is |
| `soak` | Six of them taken, given back, hidden and lost from sight at random for 6000 steps, with stops of seconds: whoever is alive and in sight is drawn within three frames of the last change |
