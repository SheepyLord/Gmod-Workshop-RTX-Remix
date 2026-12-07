# 0366. A server script's error goes through GMod's own protected call

- Status: Accepted 2026-12-06, the user's "Yes, fix it here" to "Should server-script errors also reach the server the
  way a vanilla client's do?"
- Supersedes item 1 of [ADR 0363](0363-the-server-view-stands-aside-instead-of-disconnecting.md) (the module printed
  the error itself). The rest of ADR 0363 and the view of [ADR 0364](0364-the-server-view-is-a-live-window-on-the-game.md)
  are unchanged.

## Context

Under the server view the module ran each server file and `LuaCmd` in a protected call of the view's own and printed
a failure as one `[ERROR] <message>` line. A vanilla client prints GMod's own report, `[<add-on>] <message>` with the
stack, counts it towards the server's limit of Lua errors and sends it to the server. The live check's server log
showed `<player> Lua Error: [ERROR] LuaCmd:1: ...` with its stack for the loader-off client's deliberate `SendLua`
error and nothing for the RTX client's: a server that makes clients fail on purpose could tell an RTX player apart,
and server owners did not get RTX players' errors.

## Decision

1. The view only compiles a server chunk into itself (`prepare`); the module runs it with
   `ILuaInterface::CallFunctionProtected`, GMod's own protected call, which reports a failure the way the game
   reports any client Lua error. No frame of the view is on the failing stack. An `include`'s return values stay.
2. A syntax error gives no chunk. The module then calls GMod's own `RunStringEx` with the original arguments: it
   compiles the same source, finds the same error, reports it as without the view and runs nothing.
3. After the chunk the module calls the view's `finish`, which gives a hook library the file installed the
   package's hooks (ADR 0364 item 2).

## Consequences

- A broken server script costs an RTX player what it costs a vanilla player: GMod's error report, sent to the
  server, and counted towards the server's error kick.
- A view bug that makes server code fail now counts towards that kick too, as the user's test of 2026-12-06 showed
  with errors GMod already reported (hooks, net messages). Such failures are bugs to fix, not to hide.
- An error in a file a server's `include` ran shows one more `[C]` frame than without the view (the view's include
  calls GMod's).

## Verification

[`test_server_view.py`](../../tools/tests/test_server_view.py.md) (`compile`: a syntax error gives no chunk, a
prepared chunk runs in the view), and the live checks against the loader-off control in the
[merge report](../handover/server-view-merge-report.md#after-the-users-test-on-their-server): the console's report and
what the server receives.
