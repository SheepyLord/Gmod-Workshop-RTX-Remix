# test_mcp_copies.py

Tests of [`mcp_copies.py`](../mcp_copies.py.md), no game needed: Folders: a test copy allowed, the Steam-managed install refused while a sibling copy is not, folders without a game; copies from the environment and from copies.json; resolve; describe reading the loader's state. The lock: exclusive, released by its owner only, another task's lock never touched, this tool's stale lock moved aside only when no game runs; a stop ends the wait at once. The ledger: the paths it may hold (and traversal, other add-ons, other modules and files refused), add, and clean with the live add-on and screenshots kept.

Run with the folder's other tests, from `tools/gmod_mcp`: `python -m unittest discover -s tests` (`tools\test.ps1` does, on its hidden desktop).
