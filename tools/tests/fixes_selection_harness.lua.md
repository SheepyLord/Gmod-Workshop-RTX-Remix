# fixes_selection_harness.lua

Run `luajit tools/tests/fixes_selection_harness.lua <worktree>`. It executes the real fixes autorun in fresh client realms up to the NikNaks handoff. Both lines report the same Lua branch string. Cases cover the two on-disk DLL layouts, both or neither file present, incorrect layout hints in both directions, Lua source prefixes, preservation of unrelated errors including non-string objects, and the multiplayer missing-module message. A double mismatch must print one line naming both attempts in order and propagate the exact second error.

The harness also executes the shipped Water and debug Lua against mocked module functions. A reported or confirmed classic line must make zero optional native calls. An X session exercises the existing Water fallback for a missing module or failed require. It prints PASS and returns zero on success. It writes no files.
