# mcp_protocol.py

The message layer of the GMod MCP server, with no game and no I/O: what [`mcp_server.py`](mcp_server.py.md) and
[`mcp_tools.py`](mcp_tools.py.md) share.

| Name | Does |
|---|---|
| `decode(line)` | One stdio line as a list of messages (an object, or a batch array); `RpcError` -32700 for text that is not UTF-8 JSON, -32600 for JSON that is not message objects |
| `encode(message)` | Compact JSON and one newline; line breaks inside strings are escaped, NaN refused |
| `kind(message)` | `request`, `notification`, `response` or `invalid` (no `"jsonrpc": "2.0"`, an id that is not a string or an integer, a method that is not a string) |
| `negotiate(version)` | The client's version when supported (`2025-11-25`, `2025-06-18`, `2025-03-26`, `2024-11-05`), else the newest |
| `result`, `error`, `notification` | Message shapes |
| `text`, `image`, `tool_result`, `as_text` | Tool result content: text, a base64 image with its MIME type, `isError`, optional `structuredContent` |
| `validate(schema, value)` | The JSON Schema subset the input schemas use: `type` (one or a list; booleans are not integers), `enum`, `required`, `properties`, `additionalProperties: false`, `items`, `minItems`/`maxItems`, `minLength`/`maxLength`, `pattern`, `minimum`/`maximum`. Returns the problems, empty when valid |
| `Tool`, `schema(...)` | A tool's name, description, input schema, handler and annotations (`readOnlyHint`, `destructiveHint`, `idempotentHint`, `openWorldHint`); an object schema with `additionalProperties: false` |

Usage: imported only. Tests: [`tests/test_mcp_protocol.py`](tests/test_mcp_protocol.py.md).
