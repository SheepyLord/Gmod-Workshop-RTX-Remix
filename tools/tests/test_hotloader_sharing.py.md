# test_hotloader_sharing.py

What a guest of a server fetches of its characters and what that costs the server (ADR 0584): runs the thirteen scenarios of
[hotloader_sharing_harness.lua](hotloader_sharing_harness.lua.md) with the shipped `sharing.lua`. That nothing is fetched when a server
only tells of its characters is in [mmd_lazy_load_harness.lua](mmd_lazy_load_harness.lua.md), scenario `client_missing_carrier`; what stands
in the world meanwhile in [hotloader_absence_harness.lua](hotloader_absence_harness.lua.md).

Usage: `python -m unittest tools.tests.test_hotloader_sharing`. Needs LuaJIT, else it is skipped. Writes no file; exit code 1 when a
scenario fails.
