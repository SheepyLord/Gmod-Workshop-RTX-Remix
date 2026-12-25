# debris_draw.lua

Draws the pieces that are not part of a settled pile, included by [`debris.lua`](debris.lua.md). `Add` and `Remove` keep them
by material. `Draw(view)` binds each glass once, then the edges of what is nearer than 900 units, then the clumps of tempered
glass; hidden, distant and sub-pixel pieces are skipped before their matrices are touched. It makes no table, vector or
matrix. Returns how many draws and how many skipped.

Meshes of erased pieces go into a queue (`RetirePiece`, `Retire`; a chip's shape is everybody's and stays): releasing one can
wait for the renderer. `Tick` frees at most 24 a frame, `ClearRetired` all of them. No files, no hooks.
