# nativeloader_luajit.lua (client)

Client realm, RTX starts only ([ADR 0404](../../../../../docs/decisions/0404-luajits-trace-limits-raised.md)). Raises
LuaJIT's two trace limits at load with `jit.opt.start("maxtrace=8000", "maxmcode=16384")`: GMod runs LuaJIT 2.1.0-beta3
with LuaJIT's own 1,000 traces and 512 KiB of machine code, and a game whose hot Lua needs more makes LuaJIT flush every
trace and compile it again, over and over (with 1,500 distinct hot functions a frame: 17 ms a frame, p99 28 ms, against
5 ms, p99 8.5 ms, with the limits raised; measured in the PoC). Nothing else of LuaJIT's options changes. Does nothing
where `jit.opt.start` is missing.

Once per map, at the first `Think` after `InitPostEntity`, it calls `jit.flush()`
([ADR 0521](../../../../../docs/decisions/0521-code-compiled-while-loading-is-thrown-away-once.md)): functions that LuaJIT
compiled while the code owning their outer locals was still running store into those locals without telling the garbage
collector, for as long as the compiled code lives. LuaJIT compiles hot functions again at once, now safely. With
`developer 1` one line says how long the flush took.

Setting: `nativeloader_luajit_limits` (client, archived, default 1); 0 puts `maxtrace=1000`, `maxmcode=512` back and
flushes (a comparison in one session), 1 raises them again. The server realm's twin is
[`server/nativeloader_luajit.lua`](../server/nativeloader_luajit.lua.md). Tests:
[`speedups_harness.lua`](../../../../tests/speedups_harness.lua.md).
