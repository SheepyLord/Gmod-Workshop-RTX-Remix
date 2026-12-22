# pictures.lua

A character's pictures, loaded before the character stands there. Both realms load the file. MIT, same license as Model
Hotloader.

The game loads every texture of a model in the one call that makes the model known on the host, `util.PrecacheModel` in
`mmdhl.ReadyActor` (`actors.lua`), and stands still for as long as that takes. The clients load them before, one large one a
frame and small ones together, while the model is read and fitted anyway. They are the textures the character is drawn with,
so it looks the same as before.

| Host | |
|---|---|
| `mmdhl.pictures.Ask(p, id)` | has every client load the pictures of the model `id`. Answers with a function that says true once nobody has to wait any more: the client of the player `p` has them, `p` has left, or `mmdhl.pictures.Limit` (6) seconds have gone by since it was first asked |
| `mmdhl.pictures.Ready(p, id)` | whether the client of `p` has them on this map |

`mmdhl.Spawn` (`server.lua`) asks as it begins and spawns when both the fit and the pictures are ready. `Spawn_NPC` of the
Sandbox gamemode, which the NPC tab and the creator tool call, is wrapped at `Initialize`: a character whose pictures have not
been loaded on this map comes a moment later, where the player pointed when he clicked, at most 16 at a time. Every other
NPC, and every further one of the same model, comes in the same call as before.

| Client | |
|---|---|
| `mmdhl.pictures.Loaded(id)` | whether a model's pictures are there. Whoever wants to draw one asks every frame; from the first question on they are loaded. The library window's preview (`ui.lua`) and the bodygroup window's (`bodygroups.lua`) begin when it says true |

Before the first picture `native.PicturesRead(id)` has the archive read by a thread of the natives, for ten seconds at most, so
that the game finds it in memory. Older natives do not have it, and the game reads each picture itself.

The client loads what it has on its own disk and nothing else. Characters that are to come go first, at most eight in a queue,
then the model of the last preview, not those the player has clicked past. For what it does not have, or cannot read, it
answers at once, and whoever asked finds out what is wrong on the usual way.

A model that a save, a duplication or a player's choice of a player model brings is not asked for: there the game loads the
pictures as before.

Network: `mmdhl_pictures`, to the clients a number and the model's id, back the number.
