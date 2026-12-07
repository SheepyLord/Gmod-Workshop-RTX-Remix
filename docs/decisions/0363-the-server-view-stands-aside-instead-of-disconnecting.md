# 0363. The server view stands aside instead of disconnecting

- Status: Accepted 2026-12-06, from the review of `codex/rtx-server-si` before its merge, under the user's instruction
  "if you find issues or bugs, or something significant to improve on CodeX's code during the Code review, please
  address them. The changes should not affect singleplayer."
- Supersedes the local disconnects of [ADR 0356](0356-filtered-server-lua-view-with-gamemode-exception.md) and
  [ADR 0358](0358-reviewed-packed-lua-startup.md) in the cases below. The view itself, what it filters and the
  user's exceptions (the real `gmod.GetGamemode()` path, the visible RTX menu) are unchanged.

## Context

On another player's server the RTX client module runs the server's client Lua in a filtered view (ADR 0356). Wherever
the view could not follow, it ran `disconnect` before the code ran, so nothing of the package would show. Read
against what a vanilla client does, that made an RTX player leave servers a vanilla player plays on:

- **Any error in a server's client file.** The view ran each file in a protected call and disconnected when it
  failed, a syntax or run-time error included. A vanilla client prints the error and goes on; many servers carry
  an add-on with an error at load.
- **Any server on another game version, any other packer, any core of its own.** Before GMod's core libraries
  exist, only the stock bytes of the two checked builds and the one reviewed GluaPack start were let through.
  A server whose stock files differ (it updates on another day than the player) or that packs its Lua with another
  GluaPack build sends something else first, and the player was disconnected.
- **A server file over 2 MiB**, which the file record leaves out, and other source a checked native path cannot
  attribute.
- **A view that could not be built, and include calls** with an odd name or a failed probe.

The view hides what a server's probe could read. The one anti-cheat rule the package ever tripped, the reload
commands' names, is gone with the commands (ADR 0343, ADR 0361), and the receivers, messages and debug transport
ADR 0347-0349 removed do not depend on the view. Leaving a server costs the player more than being seen does.

Also, the file record and the origin check hashed every Lua file the game loaded, in single-player too, where
nothing is filtered.

## Decision

1. **A server script's own error is printed and the game goes on.** `[ERROR] <message>` goes to the player's
   console, as a vanilla client prints it; the file stops there, as it would; nothing is sent to the server.
2. **Source a checked native path cannot attribute runs in the view**, like other server Lua. The view takes
   scripts up to 64 MiB and names up to 4,096 bytes (was 2 MiB and 512).
3. **The view stands aside when it cannot follow a server's start.** Server Lua before GMod's core libraries that
   is neither pinned stock bytes nor the reviewed packed start, a view that cannot be built, a packed chunk before
   the view exists, a reviewed packed start that fails, and Lua larger than item 2's limits make the view stand
   aside for that realm: the server's Lua runs as it would without the view (as before ADR 0356), and the player
   stays. The next realm, on this server or another, starts with the view again.
4. **`include` from the view never disconnects.** A name no file can have finds nothing; a package path the server
   did not send itself is not found, as before; an include error is printed as GMod prints it.
5. **Still a disconnect:** a failure of the view after server Lua has entered it (its runner, a native exception).
   Running the rest outside the view would split one server's Lua across two environments.
6. **Nothing of this in a game this process hosts.** In single-player and on a listen host the module neither
   hashes nor classifies client Lua any more; nothing was ever filtered there.

## Consequences

- On a server the view stood aside for, server Lua sees the package as it did before ADR 0356. `NL_ORIGIN_TRACE`
  logs `fixture_env	view stands aside	<reason>`; a normal start logs nothing.
- A broken server add-on costs an RTX player the same as a vanilla player: its error line.
- The line is the module's, not GMod's: `[ERROR] <message>` without GMod's add-on prefix and stack, and it is not
  sent to the server. A vanilla client reports its client Lua errors to the server (the live check's server log shows
  `<player> Lua Error: [ERROR] LuaCmd:1: ...` for the loader-off client's deliberate `SendLua` error and nothing for
  the RTX client's), so a server that makes a client fail on purpose could tell an RTX client by the missing report.
  Running the server's chunk through GMod's own protected call instead of the view's would close it; it is left for a
  change of its own.
- Single-player and listen-host loading no longer hash every Lua file twice.

## Verification

[`test_packed_compile.py`](../../tools/tests/test_packed_compile.py.md) (a chunk before the view compiles and runs,
the module told once; it was a no-op before), the Release gate, and the sessions in the
[merge report](../handover/server-view-merge-report.md).
