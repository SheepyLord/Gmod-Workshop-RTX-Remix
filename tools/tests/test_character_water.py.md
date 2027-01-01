# test_character_water.py

Run `python tools/lib/hidden_desktop.py -- python -m unittest discover -s tools/tests -p test_character_water.py`
from the repository. The runner locates LuaJIT, invokes [the water fixtures](character_water.lua.md)
including disposed physics references, rescue status, live toggles, replacement controllers, dry recovery, placed actors and paused
rescue clocks, then checks their exit codes and pass markers. A missing LuaJIT installation skips these cases.
It reads the working tree and writes the usual test report to the console. Exit 0 means
no failures, a nonzero exit indicates an error or failed check.
