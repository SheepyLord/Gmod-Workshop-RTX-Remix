# test_mcp_protocol.py

Tests of [`mcp_protocol.py`](../mcp_protocol.py.md), no game needed: Framing (one object or a batch a line, parse and request errors, one encoded line, NaN refused), message kinds (ids that are strings or integers, never booleans or floats), version negotiation, the schema validator's rules (required, unknown arguments, types with booleans apart from integers, enum, lengths, patterns, ranges, items) and tool result and listing shapes.

Run with the folder's other tests, from `tools/gmod_mcp`: `python -m unittest discover -s tests` (`tools\test.ps1` does, on its hidden desktop).
