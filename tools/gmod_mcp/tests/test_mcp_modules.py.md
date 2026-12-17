# test_mcp_modules.py

Tests of [`mcp_modules.py`](../mcp_modules.py.md), no game needed: The compiler's command line and DLL names, names and realms refused, the vendored headers and the template present, build numbers per name, on another server a server module refused and a client module built into the copy's `lua/bin` (with a stand-in compiler), no build before a map, loading without a build; and, where the x64 MSVC compiler is installed (skipped otherwise, or with GMOD_MCP_SKIP_COMPILE=1), the template compiled against third_party/gmod/include into a DLL that exports gmod13_open and gmod13_close, and a compile error reported.

Run with the folder's other tests, from `tools/gmod_mcp`: `python -m unittest discover -s tests` (`tools\test.ps1` does, on its hidden desktop).
