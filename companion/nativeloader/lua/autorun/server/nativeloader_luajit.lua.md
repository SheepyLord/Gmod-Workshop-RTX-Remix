# nativeloader_luajit.lua (server)

Server realm of a game the player runs, RTX starts only ([ADR 0404](../../../../../docs/decisions/0404-luajits-trace-limits-raised.md)):
the same two limits as the client realm's [`client/nativeloader_luajit.lua`](../client/nativeloader_luajit.lua.md)
(`maxtrace=8000`, `maxmcode=16384` KiB) for the add-ons' server Lua. Setting: `nativeloader_luajit_limits_server`
(archived, default 1); 0 puts LuaJIT's limits back and flushes. Once per map, at the first `Think` after
`InitPostEntity`, it calls `jit.flush()` like the client's file, for the same reason
([ADR 0521](../../../../../docs/decisions/0521-code-compiled-while-loading-is-thrown-away-once.md)). Tests: [`speedups_harness.lua`](../../../../tests/speedups_harness.lua.md).
