# test_second_copy.py

The glass, fire and smoke, the sounds and RTX Water run once in a guest's game: this computer's own copy, started by the RTX client module on a server that
blocks client Lua, stands down when the server has sent its own (ADR 0584). Runs [second_copy_harness.lua](second_copy_harness.lua.md) for the
three autorun files.

Usage: `python -m unittest tools.tests.test_second_copy`. Needs LuaJIT, else it is skipped. Writes no file; exit code 1 when one fails.
