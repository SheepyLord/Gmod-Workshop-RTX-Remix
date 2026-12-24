# test_hotloader_first_character.py

Checks that the models only the first Model Hotloader character of a map needs come while the map loads, and only when there
are characters on this computer. It runs
[`hotloader_first_character_harness.lua`](hotloader_first_character_harness.lua.md) with LuaJIT and is skipped without it.

Usage: `python -m unittest tools.tests.test_hotloader_first_character` from the repository. No side effects.
