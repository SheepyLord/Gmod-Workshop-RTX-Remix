# test_entity_draw.py

Runs [entity_draw_harness.lua](entity_draw_harness.lua.md) in LuaJIT: what the RTX fixes' draw fix tells the engine for a
draw, and when the render core lets the Lua collector run. Skipped without LuaJIT. Reads the packaged Lua, writes nothing.

`python -m unittest discover -s tests -p test_entity_draw.py` from `tools/`; exit code 0 when all pass.
