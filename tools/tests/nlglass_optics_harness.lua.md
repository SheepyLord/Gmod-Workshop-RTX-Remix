# nlglass_optics_harness.lua

Checks the tool "Glass & Optics" in plain LuaJIT ([`test_nlglass_optics.py`](test_nlglass_optics.py.md) runs all modes) and writes a body as text.

```powershell
luajit tools/tests/nlglass_optics_harness.lua glass/addon/lua <mode>
```

| Mode | What it checks |
|---|---|
| `shapes` | every body at its least, usual and largest numbers in all combinations: closed (each edge in exactly two triangles, once each way, as 32-bit numbers), corners clockwise from outside, no empty triangle, unit normals; on round faces the true surface's normals and places; its volume by the book; at most 30,000 corners a mesh |
| `physics` | the parts for the engine: 4 to 200 corners, a third of a unit thick or more, together as far out as the body and nowhere beyond it; a hollow lens stays hollow |
| `looks` | the text there and back, and refused when it is not ours; what the renderer is told; focal lengths against the lensmaker's formula and a ray near the axis; weights; the slots; where each body stands on floors, walls and ceilings |
| `engine` | the tool's three clicks, undo, limits, protected and unsuitable things; duplicates; the entity's weight and collision; who joins; then a player's computer: the renderer told before a slot is drawn with, sight and out of sight, another tool's paint, one mesh for equal bodies, Source and back, the preview, an older renderer; at the end no hook and no mesh is left |
| `page` | the tool's page: every swatch and shape writes the tool's one text, what a metal lacks is grey, sizes are remembered, a text from elsewhere is followed; the words about where light meets; the group "Light through glass" |
| `dump <shape> [numbers...]` | prints the glass of a body, a line a triangle: nine places, nine normals. The renderer's tests read this |

**Exit:** 0 and `<mode> OK`, else an error. Writes nothing.
