# solid_color_harness.lua

Loads the RTX fixes' `cl_fix_solid_color_materials.lua` with stubs of Garry's Mod's API and of the module's
`HashCollisionFixer`, which counts each file it would read. The module reads a file completely before it leaves out a texture
above 512 pixels, so the script asks the loaded texture for its size first.

Usage: `luajit tools/tests/solid_color_harness.lua <cl_fix_solid_color_materials.lua>`. Three textures too large in one or
both directions are answered without their file. Those of exactly 512 pixels, smaller ones, two of a single colour, one
loaded below its file's size (a lower texture quality), one without a file and a render target go through the check as
before. Nothing is asked twice. Prints `PASS ...`; a failed check raises an error (exit code 1). Reads only the given
script and writes nothing.
