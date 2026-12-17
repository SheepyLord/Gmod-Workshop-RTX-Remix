"""A scripted GMod MCP session in a test copy: the milestone's check that the server works end to end in a game.

It starts mcp_server.py as Claude Code would (stdio, JSON-RPC) and, as an MCP client, starts the copy's game under
the shared PoC lock, reads its status and gates, takes screenshots, runs Lua in the three realms, plays (moves the
player, spawns an NPC that greets the player through a reaction rule), writes a live Lua add-on, builds and loads a
binary module, changes and restores a convar, changes the map, and quits with the copy restored. What each step
expects follows the game's mode: single-player (developer gate open), a listen server this copy hosts (--players
2: the gate closed, console reading restricted) or a start without RTX (--rtx off: no RTXDebug). Every answer and
image goes to <evidence>/; report.json lists each step with ok and seconds. See session_check.py.md.

usage: python tools/gmod_mcp/session_check.py [--copy poc] [--map gm_construct] [--evidence <folder>]
                                              [--steps all|basic] [--rtx on|off] [--players N]
exit code: 0 when every step passed, 1 otherwise.
"""
from __future__ import annotations

import argparse
import base64
import datetime as _dt
import json
import subprocess
import sys
import threading
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
CREATE_NO_WINDOW = getattr(subprocess, "CREATE_NO_WINDOW", 0)


class Client:
    """A minimal MCP client over the server's stdio."""

    def __init__(self, evidence: Path):
        self.process = subprocess.Popen([sys.executable, "-I", "-B", str(HERE / "mcp_server.py"), "--log",
                                         str(evidence / "server.log")], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                        stderr=subprocess.DEVNULL, cwd=str(REPO), creationflags=CREATE_NO_WINDOW)
        self.answers: dict = {}
        self.changed = threading.Condition()
        self.next_id = 0
        threading.Thread(target=self._read, daemon=True).start()

    def _read(self):
        for raw in self.process.stdout:
            message = json.loads(raw)
            with self.changed:
                if "id" in message and ("result" in message or "error" in message):
                    self.answers[message["id"]] = message
                elif message.get("method") == "notifications/progress":
                    print("   ..", message["params"].get("message"), flush=True)
                self.changed.notify_all()

    def request(self, method: str, params: dict | None = None, timeout: float = 600) -> dict:
        with self.changed:
            self.next_id += 1
            request_id = self.next_id
        message = {"jsonrpc": "2.0", "id": request_id, "method": method}
        if params is not None:
            message["params"] = params
        self.process.stdin.write((json.dumps(message) + "\n").encode("utf-8"))
        self.process.stdin.flush()
        deadline = time.monotonic() + timeout
        with self.changed:
            while request_id not in self.answers:
                if time.monotonic() > deadline or self.process.poll() is not None:
                    raise TimeoutError(f"no answer to {method}")
                self.changed.wait(1)
            return self.answers.pop(request_id)

    def notify(self, method: str) -> None:
        self.process.stdin.write((json.dumps({"jsonrpc": "2.0", "method": method}) + "\n").encode("utf-8"))
        self.process.stdin.flush()

    def call(self, name: str, arguments: dict, timeout: float = 900) -> dict:
        answer = self.request("tools/call", {"name": name, "arguments": arguments,
                                             "_meta": {"progressToken": f"{name}-{self.next_id + 1}"}}, timeout)
        if "error" in answer:
            raise RuntimeError(f"{name}: {answer['error']}")
        return answer["result"]

    def close(self):
        try:
            self.process.stdin.close()
        except OSError:
            pass
        try:
            self.process.wait(timeout=240)
        except subprocess.TimeoutExpired:
            self.process.kill()


def lan_address() -> str:
    """This machine's address on its network (a listen server answers there, not on 127.0.0.1). A UDP connect only
    looks up the route; nothing is sent."""
    import socket
    probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        probe.connect(("192.0.2.1", 9))
        return probe.getsockname()[0]
    finally:
        probe.close()


def text_of(result: dict):
    texts = [item["text"] for item in result.get("content", []) if item.get("type") == "text"]
    try:
        return json.loads(texts[-1]) if texts else None
    except ValueError:
        return texts[-1]


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--copy", default="poc")
    parser.add_argument("--map", default="gm_construct")
    parser.add_argument("--second-map", default="gm_flatgrass")
    parser.add_argument("--evidence")
    parser.add_argument("--steps", choices=["all", "basic"], default="all")
    parser.add_argument("--rtx", choices=["on", "off"], default="on")
    parser.add_argument("--players", type=int, default=1)
    parser.add_argument("--client-copy", help="a second test copy (same game version) that joins this one's listen "
                                              "server without RTX; needs --players 2 or more")
    parser.add_argument("--port", type=int, default=27037, help="the listen server's port with --client-copy")
    args = parser.parse_args(argv)
    if args.client_copy and args.players < 2:
        parser.error("--client-copy needs --players 2 or more")
    stamp = _dt.datetime.now(_dt.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    evidence = Path(args.evidence) if args.evidence else REPO / "out" / "gmod_mcp" / "checks" / stamp
    evidence.mkdir(parents=True, exist_ok=True)
    single = args.players == 1
    rtx = args.rtx == "on"
    report = {"started": stamp, "copy": args.copy, "map": args.map, "players": args.players, "rtx": rtx, "steps": []}
    client = Client(evidence)
    session = None

    def step(name, tool, arguments, check=None, timeout=900):
        began = time.monotonic()
        print(f"== {name}", flush=True)
        entry = {"step": name, "tool": tool}
        number = len(report["steps"]) + 1
        try:
            result = client.call(tool, arguments, timeout)
            value = text_of(result)
            entry["is_error"] = bool(result.get("isError"))
            for index, item in enumerate(result.get("content", [])):
                if item.get("type") == "image":
                    suffix = ".png" if item["mimeType"] == "image/png" else ".jpg"
                    path = evidence / f"{number:02d}-{name}-{index}{suffix}"
                    path.write_bytes(base64.b64decode(item["data"]))
                    entry.setdefault("images", []).append(path.name)
            (evidence / f"{number:02d}-{name}.json").write_text(json.dumps(value, indent=1, ensure_ascii=False),
                                                                encoding="utf-8")
            entry["ok"] = bool(check(value, entry["is_error"])) if check else not entry["is_error"]
        except Exception as error:  # noqa: BLE001
            entry["ok"], entry["error"] = False, f"{type(error).__name__}: {error}"
            value = None
        entry["seconds"] = round(time.monotonic() - began, 1)
        print(f"   {'ok' if entry['ok'] else 'FAILED'} ({entry['seconds']} s)", flush=True)
        report["steps"].append(entry)
        (evidence / "report.json").write_text(json.dumps(report, indent=1, ensure_ascii=False), encoding="utf-8")
        return value

    def ok(value, error):
        return not error and isinstance(value, dict) and value.get("ok", True)

    try:
        init = client.request("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                                             "clientInfo": {"name": "session_check", "version": "1"}}, 60)
        client.notify("notifications/initialized")
        report["server"] = init["result"]["serverInfo"]
        report["tools"] = [tool["name"] for tool in client.request("tools/list", {}, 60)["result"]["tools"]]
        step("copies", "gmod_copies", {})
        host_start = {"copy": args.copy, "map": args.map, "rtx": rtx, "players": args.players,
                      "lock_wait_seconds": 1800, "wait_seconds": 600}
        if args.client_copy:
            host_start["port"] = args.port
        # The client waits longer than the server may wait for the lock and the map together.
        started = step("start", "gmod_start", host_start, check=lambda v, e: not e and v.get("state", {}).get("ready"),
                       timeout=1800 + 600 + 120)
        session = (started or {}).get("session")
        if not session:
            raise RuntimeError("the game did not start")
        s = {"session": session}
        mode = "singleplayer" if single else "listen_host"
        step("status", "gmod_status", s, check=lambda v, e: not e and v.get("mode") == mode and
             (v["gates"]["developer_gate"] == "open") == (single and rtx))
        step("screenshot", "gmod_screenshot", s, check=lambda v, e: not e and v.get("bytes", 0) > 10000)
        step("world", "gmod_world", dict(s, radius=1500, limit=15), check=lambda v, e: not e and "player" in v)
        step("lua-server", "gmod_lua", dict(s, realm="server", code="return game.GetMap(), #player.GetAll(), Vector(1,2,3)"),
             check=lambda v, e: ok(v, e) and v.get("value") == args.map)
        step("lua-client", "gmod_lua", dict(s, realm="client", code="return ScrW(), ScrH(), LocalPlayer():EntIndex()"),
             check=lambda v, e: ok(v, e) and v.get("values", [0])[0] > 0)
        if single and rtx:
            step("lua-menu", "gmod_lua", dict(s, realm="menu", code="return 'menu realm', collectgarbage('count') > 0"),
                 check=lambda v, e: ok(v, e) and v.get("value") == "menu realm")
        else:  # the developer gate is closed (or RTXDebug absent): refused, and said so
            step("lua-menu-refused", "gmod_lua", dict(s, realm="menu", code="return 1"),
                 check=lambda v, e: not v.get("ok") and "developer gate" in (v.get("refused") or ""))
        step("rtxdebug-status", "gmod_rtxdebug", dict(s, method="Status"),
             check=(lambda v, e: v.get("ok") and v["result"].get("can_mutate") is single) if rtx else
                   (lambda v, e: v.get("missing")))
        if args.steps == "all":
            step("player-move", "gmod_player", dict(s, action="move", forward=1, seconds=1.5),
                 check=lambda v, e: not e and "drive" in v)
            time.sleep(2)
            step("npc-spawn", "gmod_npc", dict(s, action="spawn", **{"class": "npc_citizen"}, name="mcp_greeter",
                                               distance=220, disposition="like"),
                 check=lambda v, e: not e and v.get("npc", {}).get("class") == "npc_citizen")
            step("npc-react", "gmod_npc", dict(s, action="react", npc="mcp_greeter", trigger="near", radius=400,
                                               cooldown=3, actions=[{"do": "face"},
                                                                    {"do": "say", "text": "Hello there! I saw you come in.", "delay": 0.2},
                                                                    {"do": "sound", "path": "vo/npc/male01/hi01.wav"}]),
                 check=lambda v, e: not e and v.get("rule"))
            step("player-goto", "gmod_player", dict(s, action="goto", target="mcp_greeter", radius=120, timeout=10),
                 check=lambda v, e: not e and "drive" in v)
            time.sleep(3)
            step("screenshot-npc", "gmod_screenshot", dict(s, hide_hud=False))
            time.sleep(3)
            step("events", "gmod_events", dict(s, since=0, limit=60),
                 check=lambda v, e: not e and {"react", "npc_said", "drive_done"} <= {x.get("type") for x in v.get("events", [])})
            step("npc-follow", "gmod_npc", dict(s, action="command", npc="mcp_greeter", command="follow", distance=150),
                 check=lambda v, e: not e and v.get("npc", {}).get("mcp", {}).get("following"))
            step("addon-write", "gmod_addon", dict(s, action="write", path="gmod_mcp_live/hello.lua",
                                                   content="GMODMCP_LIVE = (GMODMCP_LIVE or 0) + 1\nreturn GMODMCP_LIVE\n"))
            step("addon-run", "gmod_addon", dict(s, action="run", path="gmod_mcp_live/hello.lua", realm="server"),
                 check=lambda v, e: ok(v, e))
            # GMod's own Lua refresh (recorded, not required: it did not fire in the PoC's RTX starts), then the
            # tool's reload of a file that already ran.
            step("addon-rewrite-only", "gmod_addon", dict(s, action="write", path="gmod_mcp_live/hello.lua", reload=False,
                                                          content="GMODMCP_LIVE_VERSION = 2\nreturn GMODMCP_LIVE_VERSION\n"))
            time.sleep(4)
            refreshed = step("gmod-lua-refresh", "gmod_lua", dict(s, realm="server", code="return GMODMCP_LIVE_VERSION"),
                             check=lambda v, e: ok(v, e))
            report["gmod_lua_refresh_reran_the_file"] = (refreshed or {}).get("value") == 2
            step("addon-reload", "gmod_addon", dict(s, action="write", path="gmod_mcp_live/hello.lua",
                                                    content="GMODMCP_LIVE_VERSION = 3\nreturn GMODMCP_LIVE_VERSION\n"),
                 check=lambda v, e: not e and (v.get("reloaded", {}).get("server") or {}).get("value") == 3)
            # The client route of a hosted game does not depend on sv_allowcslua (the host's server sends it).
            step("cslua-off", "gmod_convar", dict(s, action="set", name="sv_allowcslua", value="0"),
                 check=lambda v, e: ok(v, e))
            step("lua-client-cslua-off", "gmod_lua", dict(s, realm="client", code="return GetConVar('sv_allowcslua'):GetBool(), LocalPlayer():EntIndex()"),
                 check=lambda v, e: ok(v, e) and v.get("values", [True])[0] is False)
            step("addon-autorun", "gmod_addon", dict(s, action="write", path="autorun/server/mcp_autorun_check.lua",
                                                     content="MCP_AUTORUN_CHECK = game.GetMap()\n"))
            step("module-build", "gmod_module", dict(s, action="build", name="mcpcheck", realm="server"),
                 check=lambda v, e: ok(v, e) and (v.get("load") or {}).get("ok"))
            step("module-call", "gmod_lua", dict(s, realm="server", code="return mcpcheck.Hello('agent'), mcpcheck.Sum(1, 2, 3.5)"),
                 check=lambda v, e: ok(v, e) and v.get("values", [None, 0])[1] == 6.5)
            step("module-client", "gmod_module", dict(s, action="build", name="mcpclient", realm="client"),
                 check=lambda v, e: ok(v, e) and (v.get("load") or {}).get("ok"))
            step("convar-set", "gmod_convar", dict(s, action="set", name="sv_gravity", value="300"),
                 check=lambda v, e: ok(v, e))
            step("console", "gmod_console", dict(s, commands=["echo gmod_mcp check", "nonexistent_mcp_command"]),
                 check=lambda v, e: not e and any(r.get("refusal") == "unknown_command" for r in v.get("refusals", [])))
            if not single:
                step("chat", "gmod_console", dict(s, commands=["say hello from the agent"]),
                     check=lambda v, e: not e and all(v.get("delivered") or [False]) and not v.get("refusals"))
            step("camera-shot", "gmod_screenshot", dict(s, camera={"pos": [-1100, -1400, -60], "at": [-400, -600, -144], "fov": 80}),
                 check=lambda v, e: not e and v.get("bytes", 0) > 10000)
            step("console-read", "gmod_console_read", dict(s, since="start", max_lines=40),
                 check=lambda v, e: not e and (bool(v.get("withheld")) != single))
            step("map-change", "gmod_map", dict(s, map=args.second_map, wait_seconds=300),
                 check=lambda v, e: not e and v.get("ready") and v.get("mode") == mode)
            step("autorun-loaded", "gmod_lua", dict(s, realm="server", code="return MCP_AUTORUN_CHECK"),
                 check=lambda v, e: ok(v, e) and v.get("value") == args.second_map)
            step("world-after-map", "gmod_world", dict(s, limit=5),
                 check=lambda v, e: not e and v.get("map") == args.second_map)
        if args.client_copy:
            # A second copy joins this listen server: everything the agent does there has only the player's rights.
            address = f"{lan_address()}:{args.port}"
            report["joined"] = address.rsplit(":", 1)[1]
            joined = step("join-start", "gmod_start", {"copy": args.client_copy, "connect": address, "map": None,
                                                       "rtx": False, "wait_seconds": 600},
                          check=lambda v, e: not e and v["state"].get("ready") and v["state"].get("mode") == "client")
            c = {"session": (joined or {}).get("session", "none")}
            step("join-status", "gmod_status", c, check=lambda v, e: not e and v.get("mode") == "client" and
                 v["gates"]["server_lua"].startswith("no") and v["gates"]["can_enable_cheats"] is False)
            step("join-cheat-refused", "gmod_console", dict(c, commands=["setpos 0 0 0", "r_drawothermodels 2"],
                                                            wait_seconds=1.5),
                 check=lambda v, e: not e and any(r["refusal"] == "needs_sv_cheats" and r["you_can_change_it"] is False
                                                  for r in v.get("refusals", [])))
            step("join-sv-cheats-refused", "gmod_convar", dict(c, action="set", name="sv_cheats", value="1"),
                 check=lambda v, e: not e and v.get("ok") is False and v.get("you_can_change_it") is False)
            step("join-server-lua-refused", "gmod_lua", dict(c, realm="server", code="return 1"),
                 check=lambda v, e: not v.get("ok") and "operator" in (v.get("refused") or ""))
            step("join-client-lua", "gmod_lua", dict(c, realm="client", code="return LocalPlayer():EntIndex(), game.SinglePlayer()"),
                 check=lambda v, e: (ok(v, e) and v.get("values", [0, True])[1] is False) or
                                    (not v.get("ok") and "sv_allowcslua" in (v.get("refused") or "")))
            step("join-keys", "gmod_player", dict(c, action="move", forward=1, seconds=0.5),
                 check=lambda v, e: not e and v.get("route") == "console keys")
            step("join-teleport-refused", "gmod_player", dict(c, action="teleport", pos=[0, 0, 0]), check=lambda v, e: e)
            step("host-listens", "gmod_lua", dict(s, realm="server", code=(
                "MCP_CHECK_HEARD = {} hook.Add('PlayerSay', 'gmod_mcp_check', function(ply, text) "
                "if not ply:IsListenServerHost() then table.insert(MCP_CHECK_HEARD, text) end end) return true")),
                 check=lambda v, e: ok(v, e))
            step("host-say", "gmod_player", dict(s, action="say", text="hello from the host"),
                 check=lambda v, e: not e)
            step("join-say", "gmod_player", dict(c, action="say", text="hello from the joined copy"),
                 check=lambda v, e: not e and v.get("route") == "console say" and all(v.get("delivered") or [False]))
            step("join-say-again", "gmod_player", dict(c, action="say", text="second hello"),
                 check=lambda v, e: not e and v.get("route") == "console say")
            time.sleep(1.0)  # the console's say is not paced: Source drops a line too soon after the player's last
            step("join-chat", "gmod_console", dict(c, commands=["say third hello"], wait_seconds=2),
                 check=lambda v, e: not e and all(v.get("delivered") or [False]))
            step("host-heard-chat", "gmod_lua", dict(s, realm="server", code="return MCP_CHECK_HEARD"),
                 check=lambda v, e: ok(v, e) and v.get("value") == ["hello from the joined copy", "second hello",
                                                                    "third hello"])
            step("join-module", "gmod_module", dict(c, action="build", name="joined", realm="client"),
                 check=lambda v, e: not e and v.get("ok") and ((v.get("load") or {}).get("ok") or
                                    "sv_allowcslua" in ((v.get("load") or {}).get("refused") or "")))
            step("join-server-module-refused", "gmod_module", dict(c, action="build", name="joinedsv", realm="server"),
                 check=lambda v, e: not v.get("ok") and "server realm" in (v.get("refused") or ""))
            step("join-npc-refused", "gmod_npc", dict(c, action="spawn"), check=lambda v, e: e)
            step("join-screenshot", "gmod_screenshot", c, check=lambda v, e: not e and v.get("bytes", 0) > 10000)
            step("join-console-read", "gmod_console_read", dict(c, since="start", max_lines=40),
                 check=lambda v, e: not e and bool(v.get("withheld")))
            step("host-sees-two", "gmod_world", dict(s, classes=["^player$"], limit=8),
                 check=lambda v, e: not e and v.get("humans") == 2 and
                                    all("name" not in x for x in v.get("entities", [])))
            step("join-quit", "gmod_quit", c, check=lambda v, e: not e and not v["cleanup"]["failed"], timeout=600)
        step("quit", "gmod_quit", s, check=lambda v, e: not e and v["record"].get("normal_quit") and not v["cleanup"]["failed"],
             timeout=600)
        session = None
    except Exception as error:  # noqa: BLE001
        report["error"] = f"{type(error).__name__}: {error}"
        print("ERROR", report["error"], flush=True)
    finally:
        if session:
            try:
                step("quit-after-failure", "gmod_quit", {"session": session}, timeout=600)
            except Exception:  # noqa: BLE001
                pass
        client.close()
    report["passed"] = all(entry.get("ok") for entry in report["steps"]) and "error" not in report
    (evidence / "report.json").write_text(json.dumps(report, indent=1, ensure_ascii=False), encoding="utf-8")
    print(("PASSED" if report["passed"] else "FAILED") + f": {evidence / 'report.json'}", flush=True)
    return 0 if report["passed"] else 1


if __name__ == "__main__":
    sys.exit(main())
