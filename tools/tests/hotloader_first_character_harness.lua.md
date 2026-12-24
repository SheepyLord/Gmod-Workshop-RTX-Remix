# hotloader_first_character_harness.lua

Runs the two hooks with which the Model Hotloader gets the first character of a map ready while the map loads, cut from
`native_render.lua` and `actors.lua`, with a small stand-in for the game: nothing without a character on this computer, every
model once, hidden and removed at once, none that is not there.

Usage: `luajit hotloader_first_character_harness.lua <native_render.lua> <actors.lua>`;
[`test_hotloader_first_character.py`](test_hotloader_first_character.py.md) calls it. It prints `PASS`, or fails with the check
that did not hold. It writes nothing.
