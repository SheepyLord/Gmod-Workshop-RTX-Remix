# Issue 18 in-game draw probe

Load this client Lua once after map initialization through `tools/poc_session.py run --lua tools/qa/issue18_draw_probe.lua`. Run separate sessions with the RTX and map skies. Use the same camera and keep the guard enabled.

The probe registers three sky callbacks for 30 frames. Each draws a surface rectangle, an immediate quad and a retained mesh into its own column of one 128 × 64 private colour target. It also paints a refused-material column and then a valid world control. It prints the effective sky, actual callback counts and RGB samples in that order per column (`I18_PROBE`). A zero callback count means the engine did not dispatch that event during the sample. The world column must be bright before interpreting black samples as omissions. With the RTX sky, invoked sky columns should remain black. With a map-owned sky, invoked sky columns should match the world control. The refused column should stay black in both sessions.

The probe uses a single read-back, removes its hooks and destroys its meshes. The named target and materials have the usual engine lifetime. It writes no files or settings. Its outputs are console lines rather than a process exit code.
