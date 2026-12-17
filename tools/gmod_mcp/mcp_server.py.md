# mcp_server.py

The GMod MCP server's entry point: a Model Context Protocol server over stdio (JSON-RPC 2.0, one message a line)
written with Python's standard library. The repository's [`.mcp.json`](../../.mcp.json) starts it for Claude Code
as `python -I -B tools/gmod_mcp/mcp_server.py`. Overview: [README.md](README.md); decision:
[ADR 0402](../../docs/decisions/0402-a-gmod-mcp-server-for-agents.md).

## Usage

```powershell
python -I -B tools\gmod_mcp\mcp_server.py               # stdio; logs to <main checkout>\out\gmod_mcp\server.log
python -I -B tools\gmod_mcp\mcp_server.py --log <file>  # another log file
```

`-I` keeps the working folder and user site-packages off `sys.path`; the script puts its own folder first.

## What it answers

- `initialize`: the protocol version the client asked for when it is one of `mcp_protocol.SUPPORTED_VERSIONS`,
  else the newest; capabilities `{"tools": {"listChanged": false}}`; `serverInfo` `gmod-mcp` 0.1.0; `instructions`,
  a short guide for the agent.
- `ping`, `tools/list` (the 23 tools of [`mcp_tools.py`](mcp_tools.py.md)) and `tools/call`.
- `tools/call` runs in a pool of 8 worker threads, so a long call (a game start) does not hold `ping` or another call.
  A call with `_meta.progressToken` gets `notifications/progress` at its stages. `notifications/cancelled` drops the
  answer of the call it names. An unknown tool is a JSON-RPC error (-32602); arguments that fail the tool's schema
  are a tool result with `isError` true, so the model can correct them.
- Other methods: -32601; text that is not JSON: -32700 with a null id; anything else malformed: -32600.

## Side effects

- Writes only JSON-RPC lines to stdout (`sys.stdout` is pointed at stderr); log lines go to stderr and the log file.
- The tools start games (see [`mcp_session.py`](mcp_session.py.md)). When stdin closes, a start still waiting for
  the PoC lock gives up (no game starts for a client that has gone), every game's host is told to quit its game, the server waits up to 120 s for them, removes what the sessions left in the copies and releases
  the PoC lock. A server killed outright leaves that to the hosts, which quit their games when their pipe closes.

## Exit codes

0 when stdin closed; 1 on an unexpected error at start.
