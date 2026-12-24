# test_hotloader_library_refresh.py

Load-speedup round 2 ([ADR 0238](../../docs/decisions/0238-the-hotloaders-map-start-work-once-and-after-the-map-runs.md)):
the Model Hotloader's character library is built again once for a server's whole catalog, never for a single-player
catalog, and each character's `manifest.json` is decoded once. In the user's field game the library was built 94 times
at every map start (one per approved character's catalog message, each decoding 206 manifests): 51 s of
`util.JSONToTable`.

`LibraryRefreshTests` runs [hotloader_library_refresh_harness.lua](hotloader_library_refresh_harness.lua.md) with
LuaJIT once per scenario: `single_player_catalog` (93 catalog messages, no rebuild), `multiplayer_catalog` (93
messages and a withdrawal: one rebuild each, after the tick, no manifest decoded again; asks before a tick are one
rebuild) and `manifest_cache` (a second build decodes nothing; a manifest written again, of another size, new, gone and
back, with settings and a deletion still read at every build). `unlisted` checks that no
whole manifest stays in memory and that a hidden character shown again needs no decoding.

`LibraryRefreshSourceTests` reads the shipped `sharing.lua`: the two catalog receivers call `catalogChanged()`, never
`library.Relist()` or `library.Refresh()` directly; the map-start restoration and `PruneRigs` read briefs of the
saved rigs, never whole ones (ADR 0515); the server's catalog request only sends the catalog: since
[ADR 0326](../../docs/decisions/0326-a-game-a-player-hosts-makes-no-saved-character-ready-ahead.md) it starts no
making ready of characters (ADR 0238's `mmdhl.readiness.HostReady` is gone from `sharing.lua` and `actors.lua`).

```powershell
python -I -m unittest discover -s tools/tests -p test_hotloader_library_refresh.py    # from the repository root
```

No game or installed data is touched; nothing is written. Requires LuaJIT for the harness (otherwise one explicit
skip). Exit 0 on pass, nonzero on an assertion, a Lua error or a timeout.
