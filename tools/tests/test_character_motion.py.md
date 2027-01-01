# test_character_motion.py

Run `python tools/lib/hidden_desktop.py -- python -m unittest discover -s tools/tests -p test_character_motion.py`
from the repository root. This invokes [character_motion.lua](character_motion.lua.md) with the checked-out
Hotloader Lua and the generated active fixture. It needs LuaJIT, and skips if LuaJIT is unavailable.
The only output is the test report. It makes no game, network or package changes.
A failed assertion or a timeout causes a nonzero exit.
