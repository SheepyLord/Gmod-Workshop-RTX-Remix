# nativeloader_sqlite.lua (client)

Client realm, RTX starts only ([ADR 0405](../../../../../docs/decisions/0405-gmods-databases-in-wal-mode.md)). Keeps
GMod's client database `cl.db` in SQLite's WAL mode: GMod opens it with `journal_mode=delete` and `synchronous=0`, so
every `sql.Query` write outside a transaction creates and deletes `cl.db-journal`, 0.31-0.38 ms a write (an add-on
writing 100 rows one by one stalled a frame by 31-38 ms); in WAL a write costs 0.009 ms (measured in the copies of the
public and dev builds). At load: `PRAGMA journal_mode=WAL` when it is not WAL yet, then `PRAGMA synchronous=NORMAL`
(per connection). WAL is stored in the database file, with `cl.db-wal` and `cl.db-shm` beside it; a crash of the game
loses nothing committed. Does nothing where `sql` is missing.

Setting: `nativeloader_sqlite_wal` (client, archived, default 1); 0 sets `journal_mode=DELETE` (now, and so the next
start keeps it), 1 WAL again. The server realm's twin (`sv.db`) is
[`server/nativeloader_sqlite.lua`](../server/nativeloader_sqlite.lua.md). Tests:
[`speedups_harness.lua`](../../../../tests/speedups_harness.lua.md).
