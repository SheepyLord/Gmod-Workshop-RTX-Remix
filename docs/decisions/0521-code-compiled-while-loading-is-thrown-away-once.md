# 0521. Code LuaJIT compiled while loading is thrown away once per map

- **Status** Accepted 2026-12-23, in the performance round "turbo".
- **Scope** The companion's Lua, client and server realms, RTX starts
  ([`client/nativeloader_luajit.lua`](../../companion/nativeloader/lua/autorun/client/nativeloader_luajit.lua.md),
  [`server/nativeloader_luajit.lua`](../../companion/nativeloader/lua/autorun/server/nativeloader_luajit.lua.md)).
  Adds to [ADR 0404](0404-luajits-trace-limits-raised.md), whose limits stay.

## Context

A test session with new Hotloader Lua, not released, crashed inside LuaJIT on a table that Lua's garbage collector had
freed although it was still referenced. Looking for a cause turned up a defect of the LuaJIT in Garry's Mod
(2.1.0-beta3):

- A function assigns a new table, string or function to a local of an outer scope, and is compiled while that outer scope
  is still running. For a file-level local that is while the file loads; for a local captured by an inner function, while
  the outer function or coroutine runs.
- LuaJIT compiles the store without the collector's barrier, which is right for a scope that still runs. The compiled code
  is not given up when the scope ends.
- A store by that code while a collection marks is not seen by the collector. At the end of the collection the new value
  is freed, and the local still points to it. Whoever reads it next reads memory that belongs to something else.
- The function need not be hot: LuaJIT counts calls in 64 counters shared by all code, so any single call can be the one at
  which a function is compiled.

Measured in the game's own `lua_shared.dll`, outside the game: 300 of 300 such stores left the collector unaware with the
compiler on, 0 of 300 with it off; a table followed to the end of its collection was freed and still referenced.

LuaJIT throws all compiled code away when it reaches its limits. With its own limits the unsafe code of that test was gone
after 2,062 new pieces of hot code; with the limits of ADR 0404 it was still there after 6,000. So the raised limits make
the defect last.

The library file of the crashed session has the pattern (`rows`, replaced by `publish()`, which also runs once while the
file loads). Loaded 4,000 times in the game's LuaJIT with stand-ins for the game, it was left with the unsafe store in 88
starts, and the next list it published went unseen by the collector in all 88. The released file: 0 of 4,000. So this very
likely caused the crash; the dump of the crash holds no Lua heap and cannot prove it.

## Decision

Each realm calls `jit.flush()` once per map, at the first `Think` after `InitPostEntity`: by then the main chunks of all
files loaded for the map have ended, and so have the `InitPostEntity` handlers, whose own locals are captured the same way.

- Not at `InitPostEntity` itself: its handlers are still running then.
- Not again and again: every flush makes the hot code of the game run interpreted until it is compiled anew.
- Not a change to LuaJIT in memory: that would cure every case, but needs a checked patch for each build of the game.

## Consequences

- Every function that became hot during loading is compiled again, with its outer locals closed and the barrier in place:
  0 of 300 unsafe stores after the flush, with the shipped files in the game's LuaJIT, both realms.
- In the game (gm_construct, 535 characters in the library, the whole package): one flush per realm while loading, from these
  two files; a function planted at the start of loading with the unsafe store was gone at the first check, and a checker of
  Lua's heap found nothing in 44 collections on the client and 185 on the server. There was no control run in the game
  without the flush; outside the game the same function stays unsafe without it.
- The flush took 0.1 to 1.2 ms. In three sessions the first second after it ran 1 to 4 ms a frame slower than the seconds
  before, on a busy machine, so this is an indication and not a measurement.
- The flush is safe where a hook may call it: 4,593 calls from hot loops, `pcall`, a hook called from C out of a hot loop, a
  metamethod and a sort comparison changed no result, and a check of the heap found nothing in 1,500 rounds.
- Not covered: files loaded later (`include`, `RunString`), and functions compiled inside a long-running function or
  coroutine that owns the locals they replace. Our own code avoids replacing an outer local from a function that runs
  often while its owner runs; it changes a table in place instead.
