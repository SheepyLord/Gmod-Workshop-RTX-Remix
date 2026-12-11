# mmd_lighting_page_harness.lua

Used by [test_mmd_lighting_page.py](test_mmd_lighting_page.py.md). `luajit mmd_lighting_page_harness.lua <lua root> rtx|norx|unknown`
loads the shipped `mmd_vmd_npc/cl_flashlight.lua` with a mocked GMod (hooks, convars, `spawnmenu`, a recording
panel, `DBinder` that records `SetConVar`), fires `PopulateToolMenu`, builds the registered page and the shared
builder on two panels and compares what they bind. Prints `PASS lighting <mode>`; exit 1 on failure.
