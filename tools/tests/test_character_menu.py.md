# test_character_menu.py

Run `python tools/lib/hidden_desktop.py -- python -m unittest discover -s tools/tests -p test_character_menu.py`
from the repository root. Launches the [Lua fixture](character_menu.lua.md) in a fresh LuaJIT process per case and
checks the seven Hotloader catalogs for distinct keys, matching placeholders and accurate submenu paths.
The activation case distinguishes the lifetime of an entity from its current model binding.

Only the Lua cases skip without LuaJIT. Reads the Hotloader scripts and catalogs. Writes no data and needs
neither Steam nor a game install. Returns zero on success and a nonzero code on failure.
