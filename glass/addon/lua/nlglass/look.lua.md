# look.lua

`NLGlass.Look` (ADR 0550), client only: a pane's meshes and the materials of everything the add-on draws.

- **Materials.** Each kind of surface has a texture of ours (`nlglass/<name>`, 16 x 16) whose only job is a Remix hash; the
  package's Remix mod `nlglass_rtx` has the material behind it ([`tools/glass`](../../../../tools/glass/materials.py.md)).
  Where those files are missing (`Traced` false: a client without the package on a server that has it) the game's own glass
  and a thin white line do. `Material(name)` answers one object a name and turns what older servers and saves name into ours.
- **`BuildGlass(record)`**: what still stands, with its holes, and the walls of those holes. A pane is one unit thick for the
  physics and 7 mm for the eye (`Half`), as window glass is; who asks the tool for a slab gets a slab.
- **`BuildCracks(record)`**: cracks and stars as one mesh and one draw, the white hearts of the impacts as another. Tempered
  glass that still holds shows its hits and no cracks.
- **`Upload(array, count, tint, quads)`** makes a mesh through the mesh library with plain numbers: 0.2 to 0.3 ms for 1,500
  vertices, where tables of vectors took 2.5 to 4 ms. `Now` draws once without keeping a mesh.

- **Rain.** While the package's weather rains (`raining`, set by [`client.lua`](client.lua.md)), a pane of clear or tinted
  glass that has open sky before it (`Exposed`: at most two traces, once a pane) is drawn with drops that run down, upright in
  the world whichever way its axes point.

- A pane behind the eye is still drawn within `BEHIND` (1,500) units: the sun that falls through it is seen on the floor.

Meshes belong to the record; `Release(record)` destroys them.

`Tint(name)`: a glass colour as the number the native world draws a sheet of tempered glass with.
