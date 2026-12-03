# rtx_debug.lua

Client companion for RTXDebug 0.2.0. Requires the matching native module and exposes the local
rtx_debug_request console command. Requests and results are JSON under DATA/rtx_debug; each
request ID and optional process_id is validated, and every reply includes the actual process ID.
The external source/tools client selects an explicit PID/root and removes its own transport files.

Read-only diagnostics and local rtx.* rendering changes work in multiplayer. Native Lua evaluation,
gameplay/engine writes, memory writes and detours retain their single-player + cheats + insecure
gate. This companion does not change sv_allowcslua or fetch/upload data. Protocol errors are
returned locally; oversized or unserializable results fail cleanly.

Native loader (ADR 0206): before it loads the `rtxdebug` module it returns unless the companion's first autorun says this machine's loader activated RTX (`NativeLoaderRTXStart`) or the verified multiplayer initializer runs it, so a start through an off switch, a removed loader or files a loader left behind load no debug module.

The packaged adapter uses RTXFixesLoadNative after the fixes client opens. A missing debug installation reports a
local require failure. An installed binary's initialization error reaches the caller before the adapter creates its
directories or registers its shutdown hook. The native module enforces the developer gate.

The preceding fixes autorun can authorize the X binary through its successful-X flag. Its compatibility include is supplied by Water, an owner the released bootstrap still serves.
