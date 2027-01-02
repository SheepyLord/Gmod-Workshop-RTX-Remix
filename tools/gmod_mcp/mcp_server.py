"""The GMod MCP server: lets an agent such as Claude Code start, see, play and change Garry's Mod test copies.

A Model Context Protocol server over stdio (JSON-RPC 2.0, one message a line; Python's standard library only). It
opens no network listener and the games it drives open none for it: every game runs under a session host on a hidden
desktop (mcp_host.py) and is reached through its console window, files in its data folder and RTXDebug's request
protocol. The project's .mcp.json registers it for every Claude Code session in this repository. See
mcp_server.py.md and README.md.

usage: python -I -B tools/gmod_mcp/mcp_server.py [--log <file>]
"""
from __future__ import annotations

import concurrent.futures
import sys
import threading
import time
import traceback
from pathlib import Path

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

import mcp_protocol as proto  # noqa: E402

VERSION = "0.2.0"
NAME = "gmod-mcp"
INSTRUCTIONS = """Drive Garry's Mod test copies by default, or the user's own field game when they explicitly ask (allow_field=true).
Start with gmod_copies, then gmod_start (test copy on a hidden desktop, or copy='field' with allow_field=true to launch
the user's game visibly with Workshop and their settings preserved) or gmod_attach (attach to an already-running game,
such as a Steam-launched field game, without restarting it). Each session takes the shared PoC lock and returns a session id.
Look: gmod_screenshot (an image of the path-traced frame), gmod_world (player and nearby entities), gmod_events (poll
with since=next), gmod_console_read (needs -condebug), gmod_status (gates), gmod_rtxdebug, gmod_probe.
Act: gmod_player (teleport, look, move, goto, press, give...), gmod_npc (spawn, command, react rules that run in the
game), gmod_spawn, gmod_entity, gmod_camera, gmod_console, gmod_convar, gmod_remix, gmod_lua (server, client, menu).
Build: gmod_addon (Lua files the game reloads; needs gmod_start), gmod_module (C++ compiled and loaded under a fresh name).
Every answer says which route and gate it used; a refusal names the gate and whether the player could open it. In
multiplayer only engine lines about this session's own commands are read from the console.
Disconnect without closing the game with gmod_detach (unloads bridges, restores convars, cleans temporary files); quit
a launched game with gmod_quit. Idle test copies quit after 30 minutes; attached and visible field games do not."""


class Context:
    """What a tool handler gets: the session manager, progress notifications and the cancellation flag."""

    def __init__(self, server: "Server", request_id, token):
        self.server, self.request_id, self.token = server, request_id, token
        self.manager = server.manager
        self.cancelled = threading.Event()
        self.step = 0

    def progress(self, message: str) -> None:
        if self.token is None:
            return
        self.step += 1
        self.server.write(proto.notification("notifications/progress",
                                             {"progressToken": self.token, "progress": self.step, "message": message}))


class Server:
    def __init__(self, output, manager=None, tools=None, log=None):
        self.output = output
        self.write_lock = threading.Lock()
        self.log = log or (lambda text: None)
        self._manager = manager
        self._tools = tools
        self.pool = concurrent.futures.ThreadPoolExecutor(max_workers=8, thread_name_prefix="tool")
        self.calls: dict = {}
        self.initialized = False

    @property
    def manager(self):
        if self._manager is None:
            import mcp_session
            self._manager = mcp_session.Manager()
        return self._manager

    @property
    def tools(self) -> dict:
        if self._tools is None:
            import mcp_tools
            self._tools = {tool.name: tool for tool in mcp_tools.tools()}
        return self._tools

    def write(self, message: dict) -> None:
        data = proto.encode(message)
        with self.write_lock:
            self.output.write(data)
            self.output.flush()

    # ------------------------------------------------------------ dispatch

    def handle_line(self, line: bytes) -> None:
        if not line.strip():
            return
        try:
            messages = proto.decode(line)
        except proto.RpcError as error:
            self.write(proto.error(None, error.code, error.message))
            return
        for message in messages:
            self.handle(message)

    def handle(self, message: dict) -> None:
        kind = proto.kind(message)
        if kind == "invalid":
            self.write(proto.error(message.get("id"), proto.INVALID_REQUEST, "not a JSON-RPC 2.0 message"))
            return
        if kind == "response":
            return  # the server sends no requests of its own
        method, params = message["method"], message.get("params") or {}
        if kind == "notification":
            if method == "notifications/cancelled":
                call = self.calls.get(params.get("requestId"))
                if call:
                    call.cancelled.set()
            elif method == "notifications/initialized":
                self.initialized = True
            return
        request_id = message["id"]
        try:
            if method == "initialize":
                self.write(proto.result(request_id, self.initialize(params)))
            elif method == "ping":
                self.write(proto.result(request_id, {}))
            elif method == "tools/list":
                self.write(proto.result(request_id, {"tools": [tool.listing() for tool in self.tools.values()]}))
            elif method == "tools/call":
                self.call(request_id, params)
            else:
                self.write(proto.error(request_id, proto.METHOD_NOT_FOUND, f"method not found: {method}"))
        except proto.RpcError as error:
            self.write(proto.error(request_id, error.code, error.message, error.data))
        except Exception as error:  # noqa: BLE001
            self.log(traceback.format_exc())
            self.write(proto.error(request_id, proto.INTERNAL_ERROR, f"{type(error).__name__}: {error}"))

    def initialize(self, params: dict) -> dict:
        return {"protocolVersion": proto.negotiate(params.get("protocolVersion")),
                "capabilities": {"tools": {"listChanged": False}},
                "serverInfo": {"name": NAME, "title": "Garry's Mod (test copies and field game)", "version": VERSION},
                "instructions": INSTRUCTIONS}

    def call(self, request_id, params: dict) -> None:
        name = params.get("name")
        arguments = params.get("arguments") or {}
        if not isinstance(name, str) or name not in self.tools:
            raise proto.RpcError(proto.INVALID_PARAMS, f"unknown tool: {name}")
        if not isinstance(arguments, dict):
            raise proto.RpcError(proto.INVALID_PARAMS, "arguments must be an object")
        token = (params.get("_meta") or {}).get("progressToken")
        context = Context(self, request_id, token)
        self.calls[request_id] = context
        tool = self.tools[name]

        def work():
            import mcp_tools
            began = time.monotonic()
            try:
                answer = mcp_tools.run(tool, context, arguments)
            except Exception as error:  # noqa: BLE001
                self.log(traceback.format_exc())
                answer = proto.tool_result([proto.text(f"{type(error).__name__}: {error}")], is_error=True)
            finally:
                self.calls.pop(request_id, None)
            self.log(f"{name} {time.monotonic() - began:.1f} s error={answer.get('isError')}")
            if not context.cancelled.is_set():
                self.write(proto.result(request_id, answer))

        self.pool.submit(work)

    def serve(self, stream) -> None:
        for line in iter(stream.readline, b""):
            self.handle_line(line)
        self.log("stdin closed: ending")
        self.pool.shutdown(wait=False, cancel_futures=True)
        if self._manager is not None:
            self._manager.shutdown()


def main(argv: list[str]) -> int:
    output = sys.stdout.buffer
    sys.stdout = sys.stderr  # a stray print must not corrupt the protocol stream
    log_file = None
    if len(argv) == 2 and argv[0] == "--log":
        Path(argv[1]).parent.mkdir(parents=True, exist_ok=True)
        log_file = open(argv[1], "a", encoding="utf-8")
    else:
        try:
            import mcp_copies
            folder = mcp_copies.state_folder()
            folder.mkdir(parents=True, exist_ok=True)
            log_file = open(folder / "server.log", "a", encoding="utf-8")
        except OSError:
            log_file = None
    lock = threading.Lock()

    def log(text: str) -> None:
        line = f"{time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())} {text}\n"
        with lock:
            sys.stderr.write(line)
            if log_file:
                log_file.write(line)
                log_file.flush()

    log(f"{NAME} {VERSION} starting (pid {__import__('os').getpid()})")
    Server(output, log=log).serve(sys.stdin.buffer)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
