# 0349: Optional RTX debug transport stays off other servers

- **Status:** Accepted, merged into `main` on 2026-12-06 with `codex/rtx-server-si` (`a8c4f92c`); proposed 2026-12-05. The full server-invisibility goal remains open.
- **Amends:** [ADR 0052](0052-scoped-rtx-multiplayer-bootstrap.md)'s verified client catalog and [ADR 0336](0336-rtx-packages-lua-and-debugging-in-multiplayer.md)'s debug behavior on another player's server. Accepted ADR text is unchanged.
- **Scope:** The package client module built from `loader/client/catalog.cpp` and its tests. The optional debug add-on remains deployed and normally loaded in single-player/listen-host games; no loader or remote-server code changes.

## Context

The verified remote catalog loaded the optional `rtx_debug` autorun. That script loads the native RTXDebug module, creates request/result folders and a global `RTXDebug`, registers a request console command and a shutdown hook. The remote debug runner commands had already been removed, and no remote rendering feature in the tested package uses the optional debug transport. Its global was one of three RTX-related names still present in a server-sent client's `_G` probe.

## Candidate decision

The catalog excludes the `rtx_debug` add-on's Lua from forced client execution on another player's server, alongside the previously excluded automation add-on and Hotloader debug source. The deployed add-on files remain in the package and the game; normal GMod loading in single-player and on a listen host still runs the debug add-on. This removes the optional native debug global and its remote hook without changing RTX rendering or the verified package source/hash rules.

This is an actual remote load reduction, not a private answer to server Lua. The deployed debug files remain a file-probe surface, and other native/prelude globals, hooks, timers, commands reachable through private environments and renderer answers remain observable. A separate normal-loading path on an unrelated remote server still needs its own audit.

## Evidence and limits

- The client catalog's focused native suite passed 72/72 cases, including an exclusion case for the `rtx_debug` autorun. The candidate GMA `0.0.0-dev.20261205230332+nodebug` under `out/server-invisible/releases/` is 3,508,055,344 bytes, SHA-256 `bcb567ba9a799dfa57c1aadbc1197fabac99f72440be4cc9eb600d527a4c73fd`; `nlctl verify` checked 2,431 archive files.
- On the disposable Nova 1.12.0 dedicated server, the public RTX-related global count fell from **3 to 2** on Poolrooms and gm_construct; `RTXDebug` was absent. The related hook count fell by one on each map in the same probe. Public package commands and net receivers remained zero, four pooled project channels received zero messages, Nova completed verification with no detection, and the client log reported 116/107 remaster lights. Evidence: `out/server-invisible/{netreceivers-after,nodebug-after}`.
- Single-player and a two-slot listen host both reported the RTXDebug API and status present, with rendering configuration available. The single-player session kept the physical sky, RTX menu, Poolrooms reload and 116 lights before/after; the listen host kept saved Hotloader/material-editor settings and empty project userinfo. Evidence: `out/server-invisible/{nodebug-sp,nodebug-listen}`.
- The exact-candidate deliberate server-sent Lua probe still reached 44 private RTX names and 174 private commands through owned hook callback environments, listed 286 RTX-related hooks and found the package files and Lua DX prelude. The real registry's RTX-name count fell by one, to seven. Evidence: `out/server-invisible/injector-feasibility/deliberate-nodebug/`. The user's “probe finds nothing” criterion is **contradicted**.
- The exact-source `tools/test.ps1 -Config Release` gate passed in the short worktree using Python 3.12/Pillow: 63/63 CTests and 2,700 Python tests with 15 skips. Evidence: `out/server-invisible/release-gate-nodebug.log`. Broader feature and traffic actions remain untested. No main commit, push, merge, Workshop publication or field-install modification was made.
