# optics_server.lua

"Glass & Optics" on the server. `NLGlass.OpticsServer`.

| Function | What it does |
|---|---|
| `S.Give(ent, text)` | gives a prop or a body a look, or without a text what it was before. The tool, undo and others come through here |
| `S.Get(ent)` | its look as text, or nil |
| `S.Body(ply, look, shape, sizes, pos, ang, frozen)` | makes a body |
| `S.Sync(ply)` | tells somebody who joins all props that have a look, 48 a message (`server.lua` calls it with the panes) |

A prop gets one of the game's own glass or metal materials (`X.StandIn`), which every player sees, and its look goes to all clients as one line of text; the material that it
had is kept and comes back. If another tool paints it in between, that paint stays. The duplicator and saves keep look and old material (entity modifier `nlglass_optic`); in
multiplayer a duplicate may bring back only materials that the game's material tool allows.
