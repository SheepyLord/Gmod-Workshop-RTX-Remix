# test_mcp_host.py

Tests of [`mcp_host.py`](../mcp_host.py.md), no game needed: Without a game: the host's defaults, attach/field config defaults (`config-before.cfg` backup, `detach_on_eof`, `settings_back` off, `op_detach` and attached `quit` leaving the game running without sending `quit`), request dispatch (an answer, a Failure with failure true, an unexpected error, an unknown operation), a launch refused before anything starts, and the usage check (exit 2).

Run with the folder's other tests, from `tools/gmod_mcp`: `python -m unittest discover -s tests` (`tools\test.ps1` does, on its hidden desktop).
