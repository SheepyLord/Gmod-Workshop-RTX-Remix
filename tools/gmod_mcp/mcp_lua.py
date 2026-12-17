"""Lua in a running game for the GMod MCP server: which route a realm takes, the code that travels, its result.

Routes, each with the player's own rights (the user's choice of 2026-12-16; RTXDebug's developer gate is
unchanged):

- server realm: GMod's `lua_run` in the host's console, in a game this copy hosts (single-player or a listen
  server). On another server only its operator runs server Lua: refused, and said so.
- client realm: in a game this copy hosts, the host's server sends the local client a short loader with
  `SendLua`; on another server, `lua_run_cl`, which that server allows only with `sv_allowcslua 1`.
- menu realm: only RTXDebug's `Lua.Eval("menu", ...)`, behind its developer gate (single-player, -insecure,
  sv_cheats 1): GMod has no menu console runner.

The code goes into data/gmod_mcp/in/<id>.txt with a wrapper that compiles it (CompileString), runs it in pcall,
turns the values into plain JSON (vectors, angles and entities included) and writes data/gmod_mcp/out/<id>.json;
the console line only reads and runs that file, so no `;`, `//` or 512-character limit of the console applies. See
mcp_lua.py.md.
"""
from __future__ import annotations

import json
import re
import time
import uuid
from pathlib import Path

HERE = Path(__file__).resolve().parent
BRIDGE_VERSION = 1
HOST_MODES = ("singleplayer", "listen_host")
ID_RE = re.compile(r"^[0-9a-f]{16}$")

PLAIN = r'''
local function mcp_plain(v, depth, seen, budget)
    depth, seen, budget = depth or 0, seen or {}, budget or { n = 0 }
    budget.n = budget.n + 1
    if budget.n > 20000 then return "<truncated>" end
    local kind = type(v)
    if kind == "number" then
        if v ~= v or v == math.huge or v == -math.huge then return tostring(v) end
        return v
    end
    if kind == "string" or kind == "boolean" or kind == "nil" then return v end
    if kind == "Vector" then return { v.x, v.y, v.z } end
    if kind == "Angle" then return { v.p, v.y, v.r } end
    if kind == "Entity" or kind == "Player" or kind == "NPC" or kind == "Weapon" or kind == "Vehicle" or kind == "NextBot" then
        if not IsValid(v) then return "NULL" end
        local r = { index = v:EntIndex(), class = v:GetClass() }
        if v:IsPlayer() then r.player = true end
        return r
    end
    if kind == "table" then
        if depth >= 8 then return "<depth>" end
        if seen[v] then return "<cycle>" end
        seen[v] = true
        local out = {}
        for key, item in pairs(v) do
            out[type(key) == "number" and key or tostring(key)] = mcp_plain(item, depth + 1, seen, budget)
        end
        seen[v] = nil
        return out
    end
    return "<" .. kind .. ">"
end
'''

WRAPPER = r'''-- GMod MCP request {id} ({realm}); written by tools/gmod_mcp/mcp_lua.py, run once, then deleted.
local MCP_ID, MCP_TOKEN, MCP_REALM = "{id}", "{token}", (CLIENT and "client" or "server")
{plain}
local function mcp_write(body)
    body.id, body.token, body.realm, body.time = MCP_ID, MCP_TOKEN, MCP_REALM, SysTime()
    local ok, encoded = pcall(util.TableToJSON, mcp_plain(body))
    if not ok or not encoded then
        encoded = util.TableToJSON({{ id = MCP_ID, token = MCP_TOKEN, realm = MCP_REALM, ok = false,
                                     error = "the result is not JSON serializable" }})
    end
    file.CreateDir("gmod_mcp/out")
    file.Write("gmod_mcp/out/" .. MCP_ID .. ".json", encoded)
end
{bridge}
local mcp_fn = CompileString({code}, "gmod_mcp:" .. MCP_ID, false)
if not isfunction(mcp_fn) then
    mcp_write({{ ok = false, error = "syntax error: " .. tostring(mcp_fn) }})
    return
end
local function mcp_pack(...) return {{ n = select("#", ...), ... }} end
local mcp_r = mcp_pack(pcall(mcp_fn))
if not mcp_r[1] then
    mcp_write({{ ok = false, error = tostring(mcp_r[2]) }})
    return
end
local mcp_values = {{}}
for i = 2, mcp_r.n do mcp_values[i - 1] = mcp_plain(mcp_r[i]) end
mcp_write({{ ok = true, n = mcp_r.n - 1, values = mcp_values }})
'''

BRIDGE_LOAD = r'''if not (GMODMCP and GMODMCP.VERSION == {version} and GMODMCP.REALM == MCP_REALM) then
    local source = file.Read("gmod_mcp/bridge_" .. (CLIENT and "cl" or "sv") .. ".txt", "DATA")
    if not source then
        mcp_write({{ ok = false, error = "the GMod MCP bridge file is missing from data/gmod_mcp" }})
        return
    end
    RunString(source, "gmod_mcp_bridge_" .. (CLIENT and "cl" or "sv"))
end'''


def new_id() -> str:
    return uuid.uuid4().hex[:16]


def long_string(code: str) -> str:
    """`code` as a Lua long string literal that no text inside can end early."""
    level = 0
    while ("]" + "=" * level + "]") in code:
        level += 1
    return "[" + "=" * level + "[\n" + code + "]" + "=" * level + "]"


def snippet(request_id: str, token: str, code: str, bridge: bool = False, realm: str = "server") -> str:
    """The file a request runs: the wrapper around `code` (a chunk; `return` gives its values). With `bridge`, the
    realm's GMod MCP bridge is loaded first when it is missing or of another version."""
    if not ID_RE.match(request_id):
        raise ValueError("request ids are 16 hex digits")
    if not re.fullmatch(r"[0-9a-f]{8,32}", token):
        raise ValueError("tokens are hex digits")
    if realm not in ("server", "client"):
        raise ValueError("files run in the server or the client realm")
    return WRAPPER.format(id=request_id, token=token, plain=PLAIN.strip("\n"), code=long_string(code), realm=realm,
                          bridge=BRIDGE_LOAD.format(version=BRIDGE_VERSION) if bridge else "")


def runner(request_id: str) -> str:
    """The Lua that reads, deletes and runs one request file: no ';', no '//', well under the console's limit."""
    if not ID_RE.match(request_id):
        raise ValueError("request ids are 16 hex digits")
    path = f"gmod_mcp/in/{request_id}.txt"
    return (f'local f=file.Read("{path}","DATA") if f then file.Delete("{path}") '
            f'RunString(f,"gmod_mcp_{request_id}") end')


def console_line(route: str, request_id: str) -> str:
    """The console text for a route: 'lua_run' (server), 'sendlua' (the host's client) or 'lua_run_cl'."""
    code = runner(request_id)
    if route == "lua_run":
        return "lua_run " + code
    if route == "lua_run_cl":
        return "lua_run_cl " + code
    if route == "sendlua":
        # SendLua's text is limited to about 254 bytes; the runner is about 130.
        return ("lua_run for _,p in ipairs(player.GetHumans()) do if game.SinglePlayer() or p:IsListenServerHost() "
                f"then p:SendLua([[{code}]]) end end")
    raise ValueError(f"unknown route {route!r}")


def route_for(mode: str, realm: str, developer_gate: bool | None) -> tuple[str | None, str | None]:
    """(route, None) or (None, why not) for a realm in a session's mode. Modes: singleplayer, listen_host (games
    this copy hosts), client (on another server), menu (no map) and unknown."""
    if realm == "menu":
        if developer_gate:
            return "rtxdebug", None
        return None, ("the menu realm is reached only through RTXDebug's developer gate (local single-player, "
                      "-insecure and sv_cheats 1; " + ("it is closed now" if developer_gate is False else
                                                       "RTXDebug did not answer") + ")")
    if mode == "menu":
        return None, "no map is loaded: the server and client realms exist only in a game"
    if realm == "server":
        if mode in HOST_MODES:
            return "lua_run", None
        return None, ("server Lua runs only in a game this copy hosts (single-player or a listen server): on "
                      "another server only its operator can run server Lua")
    if realm == "client":
        if mode in HOST_MODES:
            return "sendlua", None
        if mode == "client":
            return "lua_run_cl", None
        return None, f"no client realm in mode {mode}"
    return None, f"unknown realm {realm!r} (server, client or menu)"


def decode_values(body: dict) -> list:
    """The values a request returned, as a list of n (JSON drops nils, and Lua's holes come back as an object)."""
    n = body.get("n") or 0
    values = body.get("values")
    out = [None] * n
    if isinstance(values, list):
        for index, value in enumerate(values[:n]):
            out[index] = value
    elif isinstance(values, dict):
        for key, value in values.items():
            try:
                index = int(key) - 1
            except ValueError:
                continue
            if 0 <= index < n:
                out[index] = value
    return out


def read_result(path: Path, request_id: str, token: str) -> dict | None:
    """The result file of one request, or None while it is missing or still being written."""
    try:
        body = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None
    if not isinstance(body, dict):
        return None
    if body.get("id") != request_id or body.get("token") != token:
        raise RuntimeError("a result file of another request or session was found")
    return body


def bridge_sources() -> dict[str, str]:
    return {"sv": (HERE / "bridge_sv.lua").read_text(encoding="utf-8"),
            "cl": (HERE / "bridge_cl.lua").read_text(encoding="utf-8")}


def wait_result(path: Path, request_id: str, token: str, timeout: float, alive=lambda: True) -> dict | None:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline and alive():
        body = read_result(path, request_id, token)
        if body is not None:
            return body
        time.sleep(0.1)
    return read_result(path, request_id, token)
