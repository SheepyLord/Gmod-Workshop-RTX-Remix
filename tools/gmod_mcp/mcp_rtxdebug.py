"""RTXDebug's external request protocol for the GMod MCP server, through a session's host.

The same protocol as the debug module's own client (packages/fixes/licenses/rtxdebug/checkout/tools/
rtxdebug_client.py): a JSON request in garrysmod/data/rtx_debug/requests/<id>.json with the game's process id, the
console command `rtx_debug_request <id>` (sent by the session's host on the game's desktop), the result in
data/rtx_debug/results/<id>.json bound to that id and process. The module's own gates decide every call; this file
only names them when one refuses (see gate_of). See mcp_rtxdebug.py.md.
"""
from __future__ import annotations

import json
import re
import time
import uuid
from pathlib import Path

METHOD_RE = re.compile(r"^(Status|RestoreAll|(Engine|Interfaces|Lua|Remix|Memory|Detours)\.[A-Za-z_][A-Za-z0-9_]*)$")
# Read-only methods (the module answers them in any RTX game it loads in): the agent may call these freely.
READ_ONLY = {"Status", "Engine.ListConsole", "Engine.GetConVar", "Engine.ConVarOverrides", "Engine.World",
             "Engine.Entities", "Engine.Entity", "Interfaces.Status", "Interfaces.Resolve", "Interfaces.Material",
             "Interfaces.Materials", "Interfaces.FileExists", "Lua.Realms", "Lua.Global", "Lua.Hooks", "Lua.GCStats",
             "Remix.Vram", "Remix.ConfigFile", "Remix.SessionConfig", "Remix.Overrides", "Remix.DebugViewFile",
             "Remix.MaterialHashes", "Remix.FindMaterialByHash", "Remix.TrackedTextures", "Remix.HashStats",
             "Remix.ExpectedApiVersion", "Memory.Modules", "Memory.Writes", "Memory.PatchList", "Detours.List",
             "Detours.Events"}
MISSING_HINT = ("RTXDebug did not answer: it loads only in an RTX start of this copy with the RTX package's add-ons, "
                "after a map has loaded, and never on another player's server (ADR 0349)")


def new_id() -> str:
    return "m" + uuid.uuid4().hex[:16]


def request_body(request_id: str, method: str, args: list, process_id: int) -> dict:
    if not METHOD_RE.match(method or ""):
        raise ValueError(f"not an RTXDebug method: {method!r} (Status, RestoreAll or <Section>.<Function>)")
    if not isinstance(args, list):
        raise ValueError("args must be a list")
    return {"id": request_id, "method": method, "args": args, "process_id": process_id}


def decode_response(raw: str, request_id: str, process_id: int) -> dict:
    """The module's answer, checked as rtxdebug_client does: the same request id and the same process."""
    body = json.loads(raw)
    if not isinstance(body, dict) or body.get("id") != request_id:
        raise RuntimeError("RTXDebug's response has an invalid or mismatched request id")
    if body.get("process_id") != process_id:
        raise RuntimeError("RTXDebug's response does not belong to this game's process")
    return body


def gate_of(error: str | None) -> str | None:
    """Which gate refused a call, from the module's own message, or None."""
    text = (error or "").lower()
    if "developer gate" in text or "sv_cheats" in text or "-insecure" in text or "single-player" in text \
            or "single player" in text or "mutation" in text:
        return "RTXDebug's developer gate (local single-player, -insecure and sv_cheats 1)"
    if "rendering" in text and "gate" in text:
        return "RTXDebug's client rendering gate (the client realm on the game thread, RemixConfig loaded)"
    if "remixconfig" in text or "rejected the config" in text:
        return "RemixConfig's list of the options the RTX package's own Lua sets (ADR 0234)"
    return None


def call(session, method: str, args: list | None = None, timeout: float = 20.0) -> dict:
    """Runs RTXDebug.<method>(*args) in the session's game and returns the module's answer ({ok, result|error}),
    with `gate` naming the gate when one refused and `missing` when the module did not answer at all."""
    args = list(args or [])
    folder = session.root / "garrysmod" / "data" / "rtx_debug"
    request_id = new_id()
    body = request_body(request_id, method, args, session.pid)
    request = folder / "requests" / f"{request_id}.json"
    response = folder / "results" / f"{request_id}.json"
    request.parent.mkdir(parents=True, exist_ok=True)
    request.write_text(json.dumps(body), encoding="utf-8")
    offset = session.log_size()
    try:
        delivered = session.send([f"rtx_debug_request {request_id}"])
        if not delivered[0]:
            return {"ok": False, "error": "the game's window did not take the console command", "missing": True}
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline and session.running():
            if response.exists():
                try:
                    answer = decode_response(response.read_text(encoding="utf-8"), request_id, session.pid)
                except ValueError:
                    time.sleep(0.1)  # still being written
                    continue
                if not answer.get("ok"):
                    gate = gate_of(answer.get("error"))
                    if gate:
                        answer["gate"] = gate
                return answer
            if session.saw_unknown_command("rtx_debug_request", offset):
                return {"ok": False, "error": MISSING_HINT, "missing": True}
            time.sleep(0.1)
        return {"ok": False, "error": f"no answer in {timeout:g} s. " + MISSING_HINT, "missing": True}
    finally:
        for path in (request, response):
            try:
                path.unlink()
            except OSError:
                pass


def developer_gate(status: dict | None) -> bool | None:
    """Whether RTXDebug.Status() says the developer gate is open (True/False), None without an answer."""
    if not isinstance(status, dict) or not status.get("ok") or not isinstance(status.get("result"), dict):
        return None
    return bool(status["result"].get("can_mutate"))
