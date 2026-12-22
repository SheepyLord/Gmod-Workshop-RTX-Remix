# 0360. RTX debug probes are single-player only

- Status: Accepted, merged into `main` on 2026-12-06 with `codex/rtx-server-si` (`a8c4f92c`); proposed 2026-12-05 on
  `codex/rtx-nova-compatibility`. Superseded for the debug runners' availability by
  [ADR 0343](0343-the-rtx-package-is-server-invisible.md): both commands exist only in single-player and on a listen
  host, and are not registered on another player's server at all.
- Supersedes the multiplayer probe decision in [ADR 0336](0336-rtx-packages-lua-and-debugging-in-multiplayer.md).

## Context

Stock Nova Defender 1.12.0 reproduced the reported behavior. It logged `poolrtx_reload` and `cfrtx_reload` as
“Cheat console command” when it enumerated the client's registered commands. Neither command was invoked during the
check. Nova's shared `x_reload` signature uses Lua pattern matching, so it matches the suffix of both command names.

## Decision

`nativeloader_debug_report` remains available in RTX sessions, including on servers with `sv_allowcslua 0`.
`nativeloader_debug_run` accepts files only in single-player. In multiplayer, it explains the restriction before
looking at the file and points to the read-only reports. The bootstrap's verified multiplayer marker also refuses
the command when that realm supplies a different answer for `game.SinglePlayer()`.

Use standard GMod command registration for the main package and related RTX add-ons. Server operators running
Nova Defender 1.12.0 can review the [server patch](../handover/nova-1.12.0-x-reload.patch) to match `x_reload` as a
whole command. Both RTX reload commands remain visible to server-provided client Lua. The exact `x_reload` command
still matches. The patch is separate from the RTX package and applies to Nova's installation on the server.

Record the Nova version, detection name and reason when a server reports another flag. The existing RTX multiplayer
bootstrap stays the feature baseline for the main package and reviewed map packages. A Workshop subscription or
`requires_remix` field alone grants no special treatment in Nova.

## Verification

Compare plain GMod, the published RTX package and the candidate on a dedicated server with `sv_allowcslua 0`.
Repeat the candidate case with the server patch. Check Nova's verification and detections, RTX startup, the remaster's
lights, the command registry and the local probe refusal. The Lua tests cover the single-player probe workflow and
the read-only reports in multiplayer.

[Nova command check](https://github.com/Freilichtbuehne/nova-defender/blob/1.12.0/lua/nova/modules/anticheat/anticheatpayload.lua#L330-L337)
· [GMod server-distributed Lua](https://wiki.facepunch.com/gmod/Global.AddCSLuaFile)

The dedicated tests confirmed both stock Nova alerts and their absence after the server patch. All clients
completed Nova verification. The same candidate kept 63 verified scripts, including the gm_construct RTX
remaster and its 107 lights, and the server's command inventory still included the RTX and ordinary test
commands. [Test report](../handover/nova-defender-compatibility-report.md).
