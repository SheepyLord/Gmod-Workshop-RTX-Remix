# test_mcp_server.py

Tests of [`mcp_server.py`](../mcp_server.py.md), no game needed: The JSON-RPC loop with stand-in tools and no session manager: the initialize answer, ping, unknown methods, notifications that get no answer, a parse error with a null id, an invalid message, the tool list, a call with progress notifications, invalid arguments as a tool error (the handler is not called), an unknown tool as a protocol error, image results passed through, and calls running beside each other with a cancelled call's answer dropped.

Run with the folder's other tests, from `tools/gmod_mcp`: `python -m unittest discover -s tests` (`tools\test.ps1` does, on its hidden desktop).
