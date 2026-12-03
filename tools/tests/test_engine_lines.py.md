# test_engine_lines.py

From `tools`, run `python -m unittest discover -s tests -p test_engine_lines.py -v`. The tests check the patch’s position after bind-pins, the recorded Git objects and every complete file against its post-image. Applying the patch backwards in a temporary Git repository checks the pre-images. The Premake check covers the two Lua names and the tier2 dependency. The SDK-free C++ regressions compile with the same MSVC runner as the other fixes patches.

Temporary files stay under `out/tmp`. No game or SDK DLL is loaded. Unittest returns zero on success. [Corresponding source](../../packages/fixes/licenses/oversized-skinning/engine-lines/README.md)

Set `NL_FIXES_BUILT` to the builder’s output directory to check both DLLs against their provenance, pinned dependencies and compiled engine-line rejection strings. The two linked-image tests skip when build outputs are unavailable.

On Windows with MSVC and those build outputs, a second test exercises the actual exported `gmod13_open` of each DLL. The [fixture builder](build_fixes_open_fixture.ps1.md) supplies local tier0, vstdlib and materialsystem stand-ins. The host stops at the first accepted-open log or at Lua’s mismatch error. Cases include executable targets in another image or private memory, a non-executable replacement, a copied table, the wrong cvar factory and short or long tables. The standalone regression also tests guard and inaccessible pages, restoration of the model-cache slot, and rejection of a different native method. No game image is loaded.
