# test_character_control.py

Run the generated stance checks from the repository root with
`python tools/lib/hidden_desktop.py --require -- python -m unittest discover -s tools/tests -p test_character_control.py`.

Starts LuaJIT with [the takeover and stance cases](character_control.lua.md) and the existing active
ragdoll harness. `VerdictTests` runs the second half of that file inside the Life harness, one scenario each.
It requires no game files and writes no fixtures. The unittest report goes to the console.
A missing LuaJIT skips this test. Exit 0 means no failures and a nonzero exit reports a failure.
