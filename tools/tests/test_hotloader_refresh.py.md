# Full client update checks

Run `tools/check.ps1 --jobs 1 --only test_hotloader_refresh`. The test
extends the simulated client from the [idle frame harness](hotloader_idle_frames_harness.lua.md)
in memory. LuaJIT loads the actual carrier, presentation and renderer hooks
and runs [the event sequences](hotloader_refresh.lua.md).
The re-entry cases cover invalidation during removal or at timeout and
protect an already reassigned storage table. Further cases run Think or a
draw before the render boundary, count the drawing entities left behind
and reuse entity numbers between a simulated server and guest.

Each case must print a pass marker and exit successfully. A failed assertion
exits nonzero. The runner skips these tests if LuaJIT is missing. It writes
no game files and requires no renderer, game session or installed assets.
