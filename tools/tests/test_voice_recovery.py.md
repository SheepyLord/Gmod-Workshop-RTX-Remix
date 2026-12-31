# Voice recovery regression suite

Run `python -B tools/lib/hidden_desktop.py -- python -B tools/tests/test_voice_recovery.py`.
The voice cases exercise [the Lua harness](voice_recovery.lua.md) with the checked-out
Life and sound sources. No game, recordings, network access or account are needed.
Chat re-entry also uses the [model lifecycle harness](hotloader_life_harness.lua.md). Each scenario runs in a separate LuaJIT process. Python reports a skip when LuaJIT is
missing, exits zero for a passing suite and exits nonzero on failure. No files are written.

The airway and reclaim cases also exercise state transitions during a
sound, manual locks, listener gain, interrupted patches and independent lips.
The breach case checks early recovery events against both snapshot orders.
