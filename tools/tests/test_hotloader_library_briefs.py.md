# test_hotloader_library_briefs.py

ADR 0514: the Model Hotloader's character library keeps a brief of each `manifest.json` (name, counts, warnings,
bounds, the two bones the window frames a character by) instead of the decoded manifest, and keeps the briefs in
`data/mmd_hotloader/library_index.json` between sessions, places as text with all their digits (Garry's Mod's JSON writer is
a unit off in the seventeenth now and then; the harness's writer always is).

`LibraryBriefsTests` runs [hotloader_library_briefs_harness.lua](hotloader_library_briefs_harness.lua.md) with LuaJIT
once per scenario. `LibraryBriefsSourceTests` reads the shipped Lua of every part: nothing but the library itself reads
`library.entries` or calls `library.Refresh` (either one decodes every manifest and keeps them), except the fixes'
imported game PBR beside a Hotloader without `library.Row`; and the licence of a VRM model is always taken from
`library.Manifest`, never from a brief.

```powershell
python -I -m unittest discover -s tools/tests -p test_hotloader_library_briefs.py    # from the repository root
```

No game or installed data is touched; nothing is written. Requires LuaJIT for the harness (otherwise one explicit
skip). Exit 0 on pass, nonzero on an assertion, a Lua error or a timeout.
