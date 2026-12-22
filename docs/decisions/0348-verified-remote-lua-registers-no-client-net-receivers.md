# 0348: Verified remote Lua registers no client net receivers

- **Status:** Accepted, merged into `main` on 2026-12-06 with `codex/rtx-server-si` (`a8c4f92c`); proposed 2026-12-05. The user's full invisibility goal remains open.
- **Amends:** [ADR 0052](0052-scoped-rtx-multiplayer-bootstrap.md)'s verified client net adapter and [ADR 0336](0336-rtx-packages-lua-and-debugging-in-multiplayer.md)'s additional RTX package Lua. The accepted records are unchanged.
- **Scope:** Package-only change to `loader/client/bootstrap.lua` embedded in `gmsv_nlrtxclient_win64.dll`; no loader or remote-server modification.

## Context

ADR 0347 suppressed the verified scripts' client-to-server sends on a remote server, including pooled channels. Their `net.Receive` calls still put about 60 package callbacks into GMod's shared client receiver table. A server-delivered client script could list those names and callbacks through `net.Receivers`, and a server that pooled the same name could invoke one. The remote renderer and tested map lighting did not depend on a matching server half.

## Candidate decision

On the forced verified-client path for another player's server, the scoped `net.Receive` accepts a valid name and callback without registering them in the engine's global table. Invalid arguments retain the original engine API and errors. The global `net` used by the server's own client Lua is unchanged. Single-player and listen-host normal loading keep their server-backed receivers and features.

This removes one actual public registration surface. Remote enhancement actions that require replies from a matching server add-on cannot complete through these suppressed receivers; the package still runs its local RTX scripts, hooks and rendering. A script that reaches the original `net.Receive` by another reference or a distinct normal-loading route is outside this adapter. The change does not hide the package's private Lua environments, hooks, files, convars or renderer.

## Evidence and limits

- The ten bootstrap LuaJIT cases pass, including valid owned receivers absent from the engine table, invalid registrations delegated with their errors, and an unrelated global receiver still registered normally.
- The GMA `0.0.0-dev.20261205223933+noreceivers` under `out/server-invisible/releases/` is 3,508,055,348 bytes, SHA-256 `acbdd4e979c70c56279d53f6ffefd9309f65ab84baef4616dd48e1fae6ba7269`; `nlctl verify` checked 2,431 archive files.
- On the same disposable Nova 1.12.0 dedicated server and fixed Poolrooms/gm_construct actions, the package-related public `net.Receivers` count fell **60/60 to 0/0**. Public package commands remained zero, four deliberately pooled project channels received zero owned messages, Nova completed verification without detections, and the client log reported 116/107 remaster lights. Evidence: `out/server-invisible/{traffic-pooled-after,netreceivers-after}`.
- Single-player kept RTX, physical sky, menu reload, 116 lights before and after, and the host debug command. A two-slot listen host kept its Hotloader/material-editor settings with project userinfo empty. Evidence: `out/server-invisible/{netreceivers-sp,netreceivers-listen}`.
- An exact-candidate deliberate server-sent script saw **zero** package net receiver names but still recovered 44 private RTX names and 174 private command names through owned hook callbacks. It listed 288 related hook IDs and found the package add-on/module/status files and Lua DX prelude. Evidence: `out/server-invisible/injector-feasibility/deliberate-noreceivers/`. The user's “probe finds nothing” result is contradicted.
- The exact-source `tools/test.ps1 -Config Release` gate passed in the short worktree using Python 3.12/Pillow: 63/63 CTests and 2,700 Python tests with 15 skips. Evidence: `out/server-invisible/release-gate-noreceivers.log`. Broader enhancement actions, native convar queries and all raw network traffic have not been checked. This proposed decision must not be described as full server invisibility.
