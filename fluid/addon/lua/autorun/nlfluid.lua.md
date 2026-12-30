# nlfluid.lua

The start of the add-on that tells the renderer of fire, smoke, steam and explosions ([README](../../../README.md)). GMod's autorun loads it in each realm.

- **Its first line** returns in a start where this machine's loader did not start RTX ([ADR 0395](../../../../docs/decisions/0395-without-rtx-the-whole-package-stands-down.md)).
- **On somebody else's server that has the package too**, the copy that the server sent runs, and this computer's own stands down
  ([ADR 0584](../../../../docs/decisions/0584-a-guest-fetches-the-characters-that-stand-there.md)).
- **A server** only hands the files on (`AddCSLuaFile`): it runs nothing and sends nothing.
- **A client** makes the global `RTXFluid` and loads the files in the order of `FILES`, then `nlfluid/blood.lua` if it is there. Loaded again in a running game, the copy
  before ends what it told first.

A client that has these files from a server alone has no module `nlfluid`: nothing runs and there is no page.

No files, no network, no exit code. Tested by [`test_fluid_addon.py`](../../../../tools/tests/test_fluid_addon.py.md) and
[`test_second_copy.py`](../../../../tools/tests/test_second_copy.py.md).
