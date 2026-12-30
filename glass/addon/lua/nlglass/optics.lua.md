# optics.lua

What things are made of ("looks"), how that is written down, and the slots that the looks in sight share. Loaded by server and client.

- `X.Looks`: the materials with the numbers of the real thing: refractive index, dispersion, the colour that light has after so many units, roughness, weight. Metals have
  the colour that they mirror. `brass` and `grip` hold the lens of the magnifying glass; nobody can choose them.
- A look that somebody chose: `{id, index, rainbow, r, g, b, density, rough, wall}`; `rainbow` and `density` are percent of the real thing's, `wall` is 0 for what is solid.
- **The text**, one line for the network, saves and duplicates: `1 crown 1.517 100 e8faf0 100 0 0`, and for a body its shape and sizes behind that (` prism 90 44 60`).
  The first number is the version. `X.Encode` writes it, `X.Decode` reads it: numbers beyond a limit are brought back to it, anything we did not write gives nil.
- `X.Numbers(look)`: what the renderer is told ([rtx_optics_api.h](../../../native/rtx_optics_api.h)). `X.Weight`, `X.StandIn` (a material that every Garry's Mod has),
  `X.Older` (the glass add-on's own material that comes nearest, for a renderer without slots), `X.CanTurn` (what may be turned into glass), `X.Put` (where a body goes).
- **Slots** (`X.Slots`): 96 textures whose only job is a name ([tags.py](../../../../tools/glass/tags.py.md)). A look keeps its slot while somebody sees it and two seconds
  more; the one unseen for longest goes first; a slot in use never changes its meaning. When all are in use, a new look shares the slot whose look is nearest.
