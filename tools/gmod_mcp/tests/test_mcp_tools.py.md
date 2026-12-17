# test_mcp_tools.py

Tests of [`mcp_tools.py`](../mcp_tools.py.md), no game needed: The tool list (unique gmod_ names, object schemas without extra properties, required names declared, descriptions and the whole list within size, a session argument on every session tool), chat text made one console line, and with a stand-in session: chat sent on another server (the console's `say`, the player tool's `say` as a console line) and through the bridge on a hosted server and in single-player, a cheat refusal saying whether the player can open sv_cheats, server tools refused on another server, the player's own keys there (+forward...-forward), sv_cheats left to the server, bad convar values refused, the live add-on's paths, error wrapping and the text cap; and both bridges compiled by LuaJIT with no name LuaJIT reserves (goto, continue).

Run with the folder's other tests, from `tools/gmod_mcp`: `python -m unittest discover -s tests` (`tools\test.ps1` does, on its hidden desktop).
