# 0404. LuaJIT's trace limits raised

- **Status** Accepted 2026-12-17 (the user's choice after the [gmod-turbo validation](../handover/gmod-turbo-validation-report.md));
  built on the branch `claude/gmod-turbo-validation-4adea4` and merged into `main` on 2026-12-17 at the user's word.
- **Scope** The companion's Lua, client and server realms, RTX starts
  ([`client/nativeloader_luajit.lua`](../../companion/nativeloader/lua/autorun/client/nativeloader_luajit.lua.md),
  [`server/nativeloader_luajit.lua`](../../companion/nativeloader/lua/autorun/server/nativeloader_luajit.lua.md)).

## Context

GMod runs LuaJIT 2.1.0-beta3 with its compiler on in the client and the server realm and LuaJIT's own limits: 1,000
traces (`maxtrace`) and 512 KiB of machine code (`maxmcode`). When a game's hot Lua needs more, LuaJIT flushes every
trace and compiles again, over and over. Measured with N distinct hot functions: 400 run the same either way; 4,000 cost
5.9 against 1.9 µs a call; with 1,500 called every frame (a stand-in for many add-ons' hooks) the frame took 17.2 and
7.6 ms (p99 27.8 and 25.0 ms) with LuaJIT's limits against 5.2 and 5.1 ms (p99 8.5 and 8.6 ms) raised. GMod blocks
`jit.attach` and `jit.util.traceinfo` answers nothing, so whether a real game passes 1,000 traces cannot be read.
gmod-turbo sets these two limits and also `jit.on()`, `hotloop`, `hotexit`, the unrolling limits, `sizemcode` and
others, and the GC's pause and step multiplier.

## Decision

The companion raises only the two limits, at each realm's load: `jit.opt.start("maxtrace=8000", "maxmcode=16384")`.
What LuaJIT compiles and how is unchanged. `nativeloader_luajit_limits 0` (client) and
`nativeloader_luajit_limits_server 0` put LuaJIT's limits back and flush, for a comparison. The menu realm is left as it
is.

## Consequences

- A game whose hot Lua passes LuaJIT's limits stops flushing; one that does not sees no change (none was measurable with
  the RTX package alone).
- Up to 16 MiB of machine code per realm instead of 512 KiB; when LuaJIT cannot place another area it flushes as it does
  today.
