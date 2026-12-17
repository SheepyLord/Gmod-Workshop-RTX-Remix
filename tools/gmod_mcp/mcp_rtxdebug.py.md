# mcp_rtxdebug.py

RTXDebug's external request protocol for the GMod MCP server, the same as the debug module's own client
(`packages/fixes/licenses/rtxdebug/checkout/tools/rtxdebug_client.py`), split so the console command goes through
the session's host on the game's desktop.

- `call(session, method, args, timeout)`: writes `garrysmod/data/rtx_debug/requests/m<16 hex>.json` (`id`,
  `method`, `args`, `process_id` of the session's game), sends `rtx_debug_request <id>`, waits for
  `data/rtx_debug/results/<id>.json`, checks its id and process (`decode_response`) and removes both files. The
  module's own gates decide each call; a refusal gets `gate` naming the gate (`gate_of`: the developer gate,
  the client rendering gate, or RemixConfig's list of ADR 0234). When the console says `rtx_debug_request` is an
  unknown command, or nothing answers, the answer has `missing` and says where RTXDebug loads: RTX starts of a copy
  with the package's add-ons, after a map, never on another player's server (ADR 0349).
- `METHOD_RE`: `Status`, `RestoreAll` or `<Engine|Interfaces|Lua|Remix|Memory|Detours>.<Function>`.
  `READ_ONLY`: the methods that change nothing (the tool reports `read_only`).
- `developer_gate(status)`: `Status().can_mutate`, or None without an answer.

Usage: imported only. Tests: [`tests/test_mcp_rtxdebug.py`](tests/test_mcp_rtxdebug.py.md).
