# nativeloader_debug.lua

Client autorun of the companion. [ADR 0336](../../../../../docs/decisions/0336-rtx-packages-lua-and-debugging-in-multiplayer.md)
added the diagnostics; [ADR 0360](../../../../../docs/decisions/0360-rtx-debug-probes-are-single-player-only.md)
limited unsigned probes to single-player. [ADR 0343](../../../../../docs/decisions/0343-the-rtx-package-is-server-invisible.md)
makes both commands exist only in a game the player hosts: **single-player or a listen server**. On another player's
server the client realm registers neither command, so a server-side Lua probe cannot list it, call it through
`ConCommand`, or read it from `concommand.GetTable()`; nothing is written to `data/` there. In a multiplayer game the
file still runs through the RTX client module's verified payload like the rest of the companion
([ADR 0052](../../../../../docs/decisions/0052-scoped-rtx-multiplayer-bootstrap.md)), but it registers nothing.
Nothing in a start where this machine's loader did not activate RTX (ADR 0206).

"Hosts" is `game.SinglePlayer()` or `LocalPlayer():IsListenServerHost()`. The callbacks are kept local until the
listen host's player exists; a quarter-second timer registers them then. Only a verified host gains the
`ShutDown` and `InitPostEntity` lifecycle hooks. The timer removes both commands and those hooks if the realm
later belongs to another player's server; a remote client has neither debug command nor lifecycle hook.
`ShutDown` removes the commands at map exit and `InitPostEntity` rechecks on the next hosted map. Each callback
checks host status again before opening a file, so a reference saved before a realm transition also refuses.

## Reports: `nativeloader_debug_report [all|session|sky|lights|remix]`

Read-only. Each report is written to `garrysmod/data/nativeloader_debug/reports/<name>.txt` (`all`, the default, writes
the four), and one console line names the files. Available only in a game the player hosts.

| Report | What it holds |
|---|---|
| `session` | the map, single player or not, the player count (no names), listen host, gamemode, whether RTX started, `sv_allowcslua`, `sv_cheats`, `r_novis`, `r_3dsky`, `mat_queue_mode`, `gmod_mcore_test`, `mat_dxlevel`; in a server's game the verified payload's record: scripts loaded, errors, the other RTX packages whose Lua joined (ADR 0336), add-ons the server loaded itself, net channels it lacks, entities it delivered |
| `sky` | `nativeloader_sky_status`'s lines and every option the companion's sky last gave Remix (`NATIVELOADER_SKY.status`, `NATIVELOADER_SKY.sentOptions`): the live side `RemixConfig.GetConfigVariable` cannot read |
| `lights` | the light updater and map-light convars, Light2RTX's entries by class and whether its map sun is muted |
| `remix` | `rtx.conf` values of the sky, light and rendering options (RemixConfig reads the file, not the live value) and, where the debug module is loaded, `RTXDebug.Remix.Vram()` |

## Probes: `nativeloader_debug_run <name>`

Runs `garrysmod/data/nativeloader_debug/probes/<name>.txt` once in a client realm the player hosts: single-player or
a listen server. On another player's server the command does not exist (ADR 0343); a realm that outlived its host
state refuses before any probe file is opened.

- **Only while the game runs.** The file must have been written after this game started (`os.time() - RealTime()`,
  5 s of slack): a probe left from an earlier start is refused with a line saying to write it again.
- **Only from that folder.** The name is 1 to 48 letters, digits, `_` or `-`; nothing is read from `addons/` or a Lua
  path, and nothing runs by itself: only when the command is typed or sent to the console.
- At most 1 MiB, text without NUL bytes, compiled as `nativeloader_debug/<name>`.
- **Output.** `garrysmod/data/nativeloader_debug/out/<name>.txt` starts with a header line; what the probe prints
  (`print`, `Msg`, `MsgN`, `MsgC`) while it runs is appended there and still printed; `debugout(...)`, which the probe
  sees as a global, appends later too (from timers or hooks). The run's time or its error with a traceback ends the
  file. One probe at a time.
- Every run prints `[nativeloader] debug probe <name> (unsigned, data/...): ran|failed in <ms> ms; output in ...`.

A probe has the client realm's full Lua: it is a developer's tool, not sandboxed. What the render guard does for any
add-on's code also applies to it (it is not on the guard's bundled list).

## For an agent

A probe or a report needs a game the player hosts: single-player or a listen server. On another player's server write
no probe and send no debug command: it is not registered there.

1. Write the probe to `<game>/garrysmod/data/nativeloader_debug/probes/<name>.txt` while the game runs.
2. Send `nativeloader_debug_run <name>` to the game's console (for example through `WM_COPYDATA`, as
   `tools/poc_session.py`'s `console()` does).
3. Read `<game>/garrysmod/data/nativeloader_debug/out/<name>.txt`.

`nativeloader_debug_report` needs no file: send it and read the reports.

## Inputs and outputs

Reads the probe file, convars and the companion's and the RTX fixes' globals; writes only below
`data/nativeloader_debug/`. No network, no settings changed by the commands themselves. Tests:
[`test_debug_commands.py`](../../../../../tools/tests/test_debug_commands.py.md).
