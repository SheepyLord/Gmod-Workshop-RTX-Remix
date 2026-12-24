# entity_draw_harness.lua

Runs two files of the RTX fixes without a game, against stand-ins for the engine:

`luajit entity_draw_harness.lua <scenario> <file> [seed]`

| Scenario | File | Checks |
|---|---|---|
| `draws` | `cl_rtx_misc.lua` | The engine calls of one draw and their order; a changed model at once, a changed sub-material within half a second; a function another add-on gave players of their own; no garbage and no frame that reads every entity's slots again |
| `trace` | `cl_rtx_misc.lua` | Nothing: prints every engine call of a random session (`seed`), to compare two versions of the file |
| `collector` | `customrender/render_core.lua` | 4,000 frames with 60 KB of garbage each: a collection begins about every 8 MB, not every frame; the heap stays bounded |
| `collector_off` | same | `rtx_rendercore_gc_step 0`: no forced step |
| `collector_old` | same | Without `newproxy`, which tells when a collection ended, every frame steps as it did before |

Entities are userdata whose metatables answer for the type first, as in the game. Prints `PASS <scenario>`; exit code 1 and
the failed check otherwise. Reads the file it is given, writes nothing.
