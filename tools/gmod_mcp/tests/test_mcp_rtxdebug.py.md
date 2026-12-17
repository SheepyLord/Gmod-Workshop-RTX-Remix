# test_mcp_rtxdebug.py

Tests of [`mcp_rtxdebug.py`](../mcp_rtxdebug.py.md), no game needed: The request body and method names, the response checks (request id and process), the gates named from the module's messages, the developer gate from Status, and the request cycle against a stand-in game: an answer with both files removed, a refusal naming the gate, the module missing (unknown command) and no answer.

Run with the folder's other tests, from `tools/gmod_mcp`: `python -m unittest discover -s tests` (`tools\test.ps1` does, on its hidden desktop).
