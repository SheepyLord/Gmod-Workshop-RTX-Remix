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

The packaged Lua adapter also requires RTXFixesXNativeReady, set by the fixes autorun after the X client opens. Other engine lines return before require, creating the request directories or registering hooks. This applies to the shipped adapter. The pinned historical source checkout remains the input for building the native debug module.
