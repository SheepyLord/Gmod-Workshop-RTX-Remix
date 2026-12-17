# mcp_lua.py

Lua in a running game for the GMod MCP server: the route a realm takes, the console line that starts it, and the
request wrapper that brings its values back.

## Routes (`route_for(mode, realm, developer_gate)`)

| Realm | Single-player or a listen server this copy hosts | Another server (`client` mode) |
|---|---|---|
| server | `lua_run` (the host's console) | refused: only that server's operator runs server Lua |
| client | `sendlua`: the host's server sends the local client a short loader with `SendLua` | `lua_run_cl`, which that server allows only with `sv_allowcslua 1` |
| menu | `rtxdebug`: RTXDebug `Lua.Eval("menu", ...)`, behind its developer gate | refused |

No map (`menu` mode): no server or client realm. A refusal says why.

## The request

`snippet(id, token, code, bridge, realm)` is the file `data/gmod_mcp/in/<id>.txt`: it compiles `code` with
`CompileString(..., false)` (a syntax error comes back as one), runs it in `pcall`, turns every returned value into
plain data (`mcp_plain`: vectors and angles as `[x, y, z]`, entities as `{index, class}`, tables to 8 levels, cycles
and more than 20,000 values marked), and writes `data/gmod_mcp/out/<id>.json` with `ok`, `n`, `values` or `error`,
the id, the session's token and the realm. With `bridge`, the realm's bridge is loaded from
`data/gmod_mcp/bridge_sv.txt` or `bridge_cl.txt` first when `GMODMCP` is missing or of another version. The code
travels inside a Lua long string whose level no text in it can close (`long_string`).

`console_line(route, id)` reads, deletes and runs that file (`runner`): no `;` (the console's separator), no `//`
(its comment) and far below its 512-character limit; the `SendLua` text stays under its 254 bytes.

`decode_values(body)` rebuilds the returned values as a list of `n` (nils included); `read_result` and
`wait_result` read a result file and refuse one of another request or session.

Usage: imported only. Tests: [`tests/test_mcp_lua.py`](tests/test_mcp_lua.py.md) (the wrapper run in LuaJIT through
lupa against stand-ins for GMod's functions).
