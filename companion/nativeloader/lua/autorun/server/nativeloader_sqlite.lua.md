# nativeloader_sqlite.lua (server)

Server realm of a game the player runs, RTX starts only ([ADR 0405](../../../../../docs/decisions/0405-gmods-databases-in-wal-mode.md)):
`sv.db` in WAL mode with `synchronous=NORMAL`, as the client realm's
[`client/nativeloader_sqlite.lua`](../client/nativeloader_sqlite.lua.md) keeps `cl.db`. Setting:
`nativeloader_sqlite_wal_server` (archived, default 1); 0 sets `journal_mode=DELETE`. Tests:
[`speedups_harness.lua`](../../../../tests/speedups_harness.lua.md).
