# 0405. GMod's databases in WAL mode

- **Status** Accepted 2026-12-17 (the user's choice after the [gmod-turbo validation](../handover/gmod-turbo-validation-report.md),
  which asked them because it changes the players' database files); built on the branch
  `claude/gmod-turbo-validation-4adea4` and merged into `main` on 2026-12-17 at the user's word.
- **Scope** The companion's Lua, client and server realms, RTX starts
  ([`client/nativeloader_sqlite.lua`](../../companion/nativeloader/lua/autorun/client/nativeloader_sqlite.lua.md),
  [`server/nativeloader_sqlite.lua`](../../companion/nativeloader/lua/autorun/server/nativeloader_sqlite.lua.md)).

## Context

GMod opens its SQLite databases with `journal_mode=delete` and `synchronous=0` (OFF). Every `sql.Query` write outside a
transaction creates and deletes the journal file: 0.31-0.38 ms a write, measured in the copies of the public and dev
builds, so an add-on writing 100 rows one by one stalls a frame by 31-38 ms. In WAL with `synchronous=NORMAL` a write
cost 0.009 ms, a read 0.003 instead of 0.012 ms. gmod-turbo switches `cl.db`, `sv.db` and `mn.db` to WAL with
`synchronous=OFF` and a 64 MiB memory map.

## Decision

The companion keeps `cl.db` (client realm) and `sv.db` (server realm of a game the player runs) in WAL: at each realm's
load `PRAGMA journal_mode=WAL` when it is not WAL yet, then `PRAGMA synchronous=NORMAL` (per connection). No memory map
or cache change. `nativeloader_sqlite_wal 0` and `nativeloader_sqlite_wal_server 0` set `journal_mode=DELETE` (now and
at each start). The menu's `mn.db` is left as it is: the menu writes rarely, and the player's setting is not known at
menu start.

## Consequences

- The journal mode is stored in the database file: `cl.db-wal` and `cl.db-shm` (and `sv.db`'s) appear beside it and
  stay after the package is removed, until something switches the journal back; GMod and SQLite read such a database
  as before.
- A crash of the game loses nothing committed; a power cut can lose the last commits, as GMod's own `synchronous=OFF`
  already can.
- A tool that copies only `cl.db` while the game runs can miss rows not yet checkpointed into it.
