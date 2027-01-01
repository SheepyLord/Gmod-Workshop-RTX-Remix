# test_character_shore.py

Run `tools\check.ps1 --only test_character_shore` to exercise
[the wet mark cases](character_shore_marks.lua.md), including narrow walls, notches, unequal fading overlaps,
full puddles, prop dividers and a moving platform under drip pressure. The test reads the shipped Lua and uses a local
LuaJIT process. It changes no game settings and writes no files. Exit 0 means the checks passed or
were skipped for missing LuaJIT. Exit 1 reports a failure.
