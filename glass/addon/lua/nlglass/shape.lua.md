# shape.lua

What broken glass looks like (ADR 0550), as plain numbers: pure Lua, client only, no engine names, no files, no state but its noise
table. [`fracture.lua`](fracture.lua.md) cuts a pane into cells with straight edges; collision, server and messages keep
those. For the eye, every edge that is a crack is bent by one smooth field of the pane, so that the rim of a hole and the
shard that left it still fit together.

Vertices are eight numbers each in a flat array (place, normal, u, v); triangles run clockwise seen from outside, Source's
front, which is also the side Remix lights a decal on. Every function takes the array and how much of it is used, and
returns the new length, so callers reuse their arrays.

| Function | What |
|---|---|
| `Field(seed, outline, impacts)` | the pane's field. Nothing moves on the frame, little beside an impact |
| `Outline(field, poly, out, step)` | a cell's bent outline; its middle; its triangles when a fan from the middle would not do |
| `Faces`, `Walls` | both faces of an outline, and the broken edge round it |
| `Network(field, cells, wanted, impacts)` | the cracks between cells, the rims of holes and the stretches on the frame. Welds corners that all but touch, joins straight stretches, and drops every stretch that hangs together with no impact and no hole |
| `Reach(impacts, size, growth)` | which stretches show: the farther from an impact, the fewer |
| `Loops`, `LoopLine`, `Hole` | the edge of what stands as closed lines; a bullet's hole |
| `Sheet(field, o, n, rim, r, lines, half, check)` | all that stands as one body with its holes (ear clipping). One pane in thirty has a line that corners leave open: `check` finds it by its area and draws cell by cell instead |
| `Ribbon`, `Star`, `Heart`, `Line` | what is laid on a cracked pane |

Checked by [`glass_look_harness.lua`](../../../../tools/tests/glass_look_harness.lua.md) on hundreds of real fractures.
