# test_ame_mounted_dds.py

Runs [the preview harness](ame_mounted_dds_harness.lua.md) with the shipped editor Lua
source and a 30 second timeout. Requires LuaJIT, otherwise the test records a skip.

From the repository root, run
`python -B -m unittest discover -s tools/tests -p test_ame_mounted_dds.py`.
No game or installation files are used. Exit 0 indicates success and nonzero indicates a failure.

The harness checks missing sizes of zero, minus one, unsigned minus one and nil. A real empty file must remain in control for all four cases.
