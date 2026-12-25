# test_hotloader_finger_reaction.py

Runs each [finger reaction scenario](hotloader_finger_reaction.lua.md) through LuaJIT. The tests read
the Model Hotloader add-on and harness, simulate the game in memory and report success or failure through
unittest. They skip if LuaJIT is unavailable.

    python tools/lib/hidden_desktop.py --require -- python -B -m unittest tools.tests.test_hotloader_finger_reaction

Exits zero if all scenarios pass or skip, nonzero on failure. The suite writes no game or package files.
