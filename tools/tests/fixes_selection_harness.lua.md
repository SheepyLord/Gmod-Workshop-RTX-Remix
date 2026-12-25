# fixes_selection_harness.lua

Run `luajit tools/tests/fixes_selection_harness.lua <worktree>`. It executes the real fixes autorun in fresh client realms up to the handoff to the fixes' map interface (`remixlua/rtx_map.lua`, ADR 0390). The fixture has no optional NikNaks module. Both lines report the same Lua branch string. Cases cover the two on-disk DLL layouts, both or neither file present, incorrect layout hints in both directions, Lua source prefixes, preservation of unrelated errors including non-string objects, and the multiplayer missing-module message. A double mismatch must print one line naming both attempts in order and propagate the exact second error.

The harness also runs the shipped Water and debug adapters in each realm. Both layouts exercise native success,
a corrected hint, an unrelated failure on either attempt, two mismatches and neither binary installed. Missing or
refused fixes keep Water on Lua and debug idle. A failed native Water initializer or a require error leaves the Lua
surface available. A successful run prints PASS, returns zero and writes no files.

Four old/new multiplayer combinations run against exact prior scripts stored with the GPL source. The cleanup scenario controls rejection, submission and completion on different frames and resumes retirement in another Lua state.
