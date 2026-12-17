"""The message layer of the GMod MCP server: JSON-RPC 2.0 over stdio as the Model Context Protocol uses it.

Pure functions and small classes, no game and no I/O: decoding and encoding one message a line, the version
handshake, a validator for the JSON Schema subset the tools' input schemas use, and the shapes of tool results
(text and image content). mcp_server.py runs the loop; mcp_tools.py defines the tools. See mcp_protocol.py.md.
"""
from __future__ import annotations

import base64
import json
import re
from dataclasses import dataclass, field
from typing import Any, Callable

JSONRPC = "2.0"
# Newest first. A client asking for one of these gets it; any other gets the newest (the client then decides).
SUPPORTED_VERSIONS = ("2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05")

PARSE_ERROR = -32700
INVALID_REQUEST = -32600
METHOD_NOT_FOUND = -32601
INVALID_PARAMS = -32602
INTERNAL_ERROR = -32603


class RpcError(Exception):
    """A JSON-RPC error that becomes the response's `error` member."""

    def __init__(self, code: int, message: str, data: Any = None):
        super().__init__(message)
        self.code, self.message, self.data = code, message, data

    def to_json(self) -> dict:
        error = {"code": self.code, "message": self.message}
        if self.data is not None:
            error["data"] = self.data
        return error


def negotiate(requested: Any) -> str:
    """The protocol version the server answers an `initialize` with."""
    return requested if requested in SUPPORTED_VERSIONS else SUPPORTED_VERSIONS[0]


def decode(line: bytes | str) -> list[dict]:
    """The messages on one line of the stdio stream: one object, or a batch (an array of objects) as the
    2025-03-26 revision allowed. Raises RpcError(PARSE_ERROR) for text that is not JSON and
    RpcError(INVALID_REQUEST) for JSON that is not a message object."""
    if isinstance(line, bytes):
        try:
            line = line.decode("utf-8")
        except UnicodeDecodeError as error:
            raise RpcError(PARSE_ERROR, f"not UTF-8: {error}") from None
    try:
        value = json.loads(line)
    except ValueError as error:
        raise RpcError(PARSE_ERROR, f"not JSON: {error}") from None
    messages = value if isinstance(value, list) else [value]
    if not messages or not all(isinstance(message, dict) for message in messages):
        raise RpcError(INVALID_REQUEST, "a message must be a JSON object")
    return messages


def encode(message: dict) -> bytes:
    """One message as one line: compact JSON (json.dumps escapes line breaks inside strings) and a newline."""
    return (json.dumps(message, ensure_ascii=False, separators=(",", ":"), allow_nan=False) + "\n").encode("utf-8")


def kind(message: dict) -> str:
    """'request', 'notification', 'response' or 'invalid'."""
    if message.get("jsonrpc") != JSONRPC:
        return "invalid"
    if "method" in message:
        if not isinstance(message["method"], str):
            return "invalid"
        if "id" not in message:
            return "notification"
        return "request" if _valid_id(message["id"]) else "invalid"
    if "id" in message and ("result" in message or "error" in message):
        return "response"
    return "invalid"


def _valid_id(value: Any) -> bool:
    return isinstance(value, str) or (isinstance(value, int) and not isinstance(value, bool))


def result(request_id: Any, value: Any) -> dict:
    return {"jsonrpc": JSONRPC, "id": request_id, "result": value}


def error(request_id: Any, code: int, message: str, data: Any = None) -> dict:
    return {"jsonrpc": JSONRPC, "id": request_id, "error": RpcError(code, message, data).to_json()}


def notification(method: str, params: dict | None = None) -> dict:
    message = {"jsonrpc": JSONRPC, "method": method}
    if params is not None:
        message["params"] = params
    return message


# ---------------------------------------------------------------- tool results

def text(value: str) -> dict:
    return {"type": "text", "text": value}


def image(data: bytes, mime: str) -> dict:
    return {"type": "image", "data": base64.b64encode(data).decode("ascii"), "mimeType": mime}


def tool_result(content: list[dict], is_error: bool = False, structured: Any = None) -> dict:
    value = {"content": content, "isError": bool(is_error)}
    if structured is not None:
        value["structuredContent"] = structured
    return value


def as_text(value: Any) -> str:
    """A tool's structured answer as the text the model reads: JSON, indented, ASCII-safe."""
    return json.dumps(value, indent=1, ensure_ascii=False, default=str, allow_nan=False) \
        if not isinstance(value, str) else value


# ---------------------------------------------------------------- the JSON Schema subset the tools use

_TYPES = {
    "object": lambda v: isinstance(v, dict),
    "array": lambda v: isinstance(v, list),
    "string": lambda v: isinstance(v, str),
    "boolean": lambda v: isinstance(v, bool),
    "integer": lambda v: isinstance(v, int) and not isinstance(v, bool),
    "number": lambda v: isinstance(v, (int, float)) and not isinstance(v, bool),
    "null": lambda v: v is None,
}


def validate(schema: dict, value: Any, where: str = "arguments") -> list[str]:
    """Problems of `value` against `schema`: type (one or a list), enum, required, properties,
    additionalProperties (false), items, minItems/maxItems, minLength/maxLength, pattern, minimum/maximum and
    oneOf of required-sets are understood; anything else is ignored. An empty list means valid."""
    problems: list[str] = []
    wanted = schema.get("type")
    if wanted is not None:
        names = wanted if isinstance(wanted, list) else [wanted]
        if not any(_TYPES.get(name, lambda v: True)(value) for name in names):
            return [f"{where}: expected {' or '.join(names)}, got {type(value).__name__}"]
    if "enum" in schema and value not in schema["enum"]:
        problems.append(f"{where}: {value!r} is not one of {schema['enum']}")
    if isinstance(value, dict):
        properties = schema.get("properties", {})
        for name in schema.get("required", []):
            if name not in value:
                problems.append(f"{where}: '{name}' is required")
        if schema.get("additionalProperties") is False:
            for name in value:
                if name not in properties:
                    problems.append(f"{where}: unknown argument '{name}'")
        for name, item in value.items():
            if name in properties:
                problems += validate(properties[name], item, f"{where}.{name}")
    if isinstance(value, list):
        if "minItems" in schema and len(value) < schema["minItems"]:
            problems.append(f"{where}: at least {schema['minItems']} item(s)")
        if "maxItems" in schema and len(value) > schema["maxItems"]:
            problems.append(f"{where}: at most {schema['maxItems']} item(s)")
        if isinstance(schema.get("items"), dict):
            for index, item in enumerate(value):
                problems += validate(schema["items"], item, f"{where}[{index}]")
    if isinstance(value, str):
        if "minLength" in schema and len(value) < schema["minLength"]:
            problems.append(f"{where}: at least {schema['minLength']} character(s)")
        if "maxLength" in schema and len(value) > schema["maxLength"]:
            problems.append(f"{where}: at most {schema['maxLength']} characters")
        if "pattern" in schema and not re.search(schema["pattern"], value):
            problems.append(f"{where}: does not match {schema['pattern']}")
    if _TYPES["number"](value):
        if "minimum" in schema and value < schema["minimum"]:
            problems.append(f"{where}: at least {schema['minimum']}")
        if "maximum" in schema and value > schema["maximum"]:
            problems.append(f"{where}: at most {schema['maximum']}")
    return problems


# ---------------------------------------------------------------- tools

@dataclass
class Tool:
    """One MCP tool: its listing and the handler that answers tools/call. The handler takes (context,
    arguments) and returns a tool result (tool_result) or a plain value, which becomes JSON text."""
    name: str
    description: str
    schema: dict
    handler: Callable[[Any, dict], Any]
    title: str = ""
    read_only: bool = False
    destructive: bool = False
    idempotent: bool = False
    open_world: bool = False
    extra: dict = field(default_factory=dict)

    def listing(self) -> dict:
        entry = {"name": self.name, "description": self.description, "inputSchema": self.schema}
        if self.title:
            entry["title"] = self.title
        entry["annotations"] = {"title": self.title or self.name, "readOnlyHint": self.read_only,
                                "destructiveHint": self.destructive, "idempotentHint": self.idempotent,
                                "openWorldHint": self.open_world}
        return entry


def schema(properties: dict, required: list[str] | None = None) -> dict:
    """An input schema: an object with these properties and nothing else."""
    value = {"type": "object", "properties": properties, "additionalProperties": False}
    if required:
        value["required"] = required
    return value
