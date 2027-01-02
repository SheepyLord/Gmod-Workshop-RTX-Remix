"""One game of the GMod MCP server, seen from the server: its host process, its console log, its mode and gates.

A Session starts mcp_host.py (through tools/lib/hidden_desktop.py unless the person asked to watch), sends it
operations, reads the game's own console.log from the start of this session only, writes the GMod MCP bridge into
the copy's data folder, runs Lua through mcp_lua's routes, and on quit removes what it put in the copy (the Ledger).
The Manager holds the sessions and the shared PoC lock. See mcp_session.py.md.

Privacy: in single-player the session's console lines are returned whole (SteamIDs masked). In any other mode they
may hold other players' chat and identities, so only lines of fixed engine and tool shapes are returned (STRICT).
"""
from __future__ import annotations

import datetime as _dt
import json
import os
import queue
import re
import subprocess
import sys
import threading
import time
import uuid
from dataclasses import dataclass, field as dc_field, asdict
from pathlib import Path

import mcp_copies
import mcp_lua
import mcp_rtxdebug

ps = mcp_copies.poc_session
HERE = mcp_copies.HERE
TOOLS = mcp_copies.TOOLS
CREATE_NO_WINDOW = getattr(subprocess, "CREATE_NO_WINDOW", 0)
HIDDEN_DESKTOP = "gmod-mcp"

MAP_MARKER = re.compile(r"(?m)^Clientside Lua startup!\s*$")
MENU_MARKER = re.compile(r"(?m)^Mounted (\d+) of (\d+) workshop addons!\s*$")
REMOUNT_MARKER = re.compile(r"(?m)^Addons have changes - remounting")
STEAMID_RE = re.compile(r"STEAM_[0-5]:[01]:\d+|\[U:1:\d+\]|\b7656119\d{10}\b")
REFUSALS = [
    ("unknown_command", re.compile(r'^Unknown command:? "?([^"\s]+)"?\s*$')),
    ("needs_sv_cheats", re.compile(r"^Can't use cheat (?:command|cvar) (\S+) in multiplayer, unless the server has "
                                   r"sv_cheats set to 1\.?\s*$")),
    ("server_operator", re.compile(r"^Can't change replicated ConVar (\S+) from console of client, only server "
                                   r"operator can change its value\s*$")),
    ("blocked", re.compile(r"^(\S+): Command is blocked!?\s*$")),
    ("blocked", re.compile(r"^Command is blocked!?\s*$")),
]
# The only line shapes returned in multiplayer: engine lines about this session's own commands and state, and the
# markers of this tool, RTXDebug and rtx_agent. Chat ("<name>: <text>") never has one of these shapes.
STRICT_SHAPES = [pattern for _, pattern in REFUSALS] + [re.compile(p) for p in (
    r'^"[A-Za-z0-9_]+" = "[^"]*"( \( def\. "[^"]*" \))?.*$',
    r"^Map: [A-Za-z0-9_\-]+\s*$", r"^Clientside Lua startup!\s*$", r"^Mounted \d+ of \d+ workshop addons!\s*$",
    r"^Connected to [0-9.:]+\s*$", r"^\[RTXDebug\] (DONE [A-Za-z0-9_-]+|Module (un)?loaded.*|JSON request dispatcher ready)\s*$",
    r"^\[RTXAgent\] DONE [A-Za-z0-9_-]+\s*$", r"^\[ERROR\] (gmod_mcp|lua_run)[^\n]*$",
    r"^Host_WriteConfiguration: Wrote cfg/config\.cfg\s*$")]


def now() -> str:
    return _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def mask(line: str) -> str:
    return STEAMID_RE.sub("<steamid>", line)


def filter_lines(text: str, strict: bool) -> tuple[list[str], int]:
    """The lines an agent may read, and how many were withheld (strict: multiplayer)."""
    lines = text.splitlines()
    if not strict:
        return [mask(line) for line in lines], 0
    kept = [mask(line) for line in lines if any(shape.match(line) for shape in STRICT_SHAPES)]
    return kept, len(lines) - len(kept)


def refusals_in(text: str) -> list[dict]:
    """The engine's refusals in console text: unknown commands, cheats, replicated variables, blocked commands."""
    found = []
    for line in text.splitlines():
        for kind, pattern in REFUSALS:
            match = pattern.match(line.strip())
            if match:
                found.append({"refusal": kind, "name": match.group(1) if match.groups() else None,
                              "line": mask(line.strip())})
                break
    return found


class HostError(Exception):
    def __init__(self, message: str, failure: bool = False):
        super().__init__(message)
        self.failure = failure


class HostLink:
    """JSON lines to and from one mcp_host.py process."""

    def __init__(self, command: list[str], log_path: Path, cwd: Path):
        log_path.parent.mkdir(parents=True, exist_ok=True)
        self.log = open(log_path, "ab")
        self.process = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=self.log,
                                        cwd=str(cwd), creationflags=CREATE_NO_WINDOW)
        self.write_lock = threading.Lock()
        self.pending: dict[int, list] = {}
        self.events: list[dict] = []
        self.changed = threading.Condition()
        self.next_id = 0
        self.closed = False
        threading.Thread(target=self._read, name="host-link", daemon=True).start()

    def _read(self) -> None:
        for raw in self.process.stdout:
            try:
                message = json.loads(raw.decode("utf-8"))
            except ValueError:
                continue
            with self.changed:
                if "event" in message:
                    self.events.append(message)
                elif message.get("id") in self.pending:
                    self.pending[message["id"]][1] = message
                self.changed.notify_all()
        with self.changed:
            self.closed = True
            self.changed.notify_all()

    def request(self, op: str, args: dict | None = None, timeout: float = 120.0):
        with self.changed:
            if self.closed:
                raise HostError("the game's host has ended")
            self.next_id += 1
            request_id = self.next_id
            slot = [None, None]
            self.pending[request_id] = slot
        line = (json.dumps({"id": request_id, "op": op, "args": args or {}}) + "\n").encode("utf-8")
        try:
            with self.write_lock:
                self.process.stdin.write(line)
                self.process.stdin.flush()
        except OSError as error:
            raise HostError(f"the game's host does not listen: {error}") from None
        deadline = time.monotonic() + timeout
        with self.changed:
            while slot[1] is None and not self.closed:
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    break
                self.changed.wait(min(remaining, 1.0))
            self.pending.pop(request_id, None)
        answer = slot[1]
        if answer is None:
            raise HostError("the game's host has ended" if self.closed else f"no answer to {op} in {timeout:g} s")
        if not answer.get("ok"):
            raise HostError(answer.get("error") or "failed", bool(answer.get("failure")))
        return answer.get("result")

    def wait_event(self, names: tuple[str, ...], timeout: float) -> dict | None:
        deadline = time.monotonic() + timeout
        with self.changed:
            while True:
                for event in self.events:
                    if event.get("event") in names:
                        return event
                if self.closed:
                    return None
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    return None
                self.changed.wait(min(remaining, 1.0))

    def event(self, name: str) -> dict | None:
        with self.changed:
            return next((event for event in self.events if event.get("event") == name), None)

    def close_input(self) -> None:
        try:
            self.process.stdin.close()
        except OSError:
            pass


@dataclass
class Options:
    map: str | None = "gm_construct"
    players: int = 1
    connect: str | None = None
    rtx: bool = True
    workshop: bool = False
    addons: bool = True
    insecure: bool | None = None
    cheats: bool | None = None
    lan: bool = True
    port: int | None = None
    visible: bool = False
    width: int = 1280
    height: int = 720
    idle_minutes: float = 30.0
    hang_grace: float = 120.0
    field: bool = False
    keep_display: bool = False
    extra: list[str] = dc_field(default_factory=list)

    def resolved(self) -> "Options":
        value = Options(**asdict(self))
        if value.insecure is None:
            value.insecure = False if value.field else (value.connect is None)
        if value.cheats is None:
            value.cheats = False if value.field else (value.players == 1 and value.connect is None)
        return value


EXTRA_RE = re.compile(r"^[+-][A-Za-z0-9_.]+$|^[A-Za-z0-9_.:/\\-]+$")


def arguments(options: Options) -> list[str]:
    """The game's command line for a session (the map comes later with Workshop add-ons or a server to join)."""
    o = options.resolved()
    args = ["-game", "garrysmod", "-multirun", "-console", "-condebug"]
    if not o.keep_display:
        args += ["-windowed", "-w", str(o.width), "-h", str(o.height)]
    if not o.workshop:
        args.append("-noworkshop")
    if not o.addons:
        args.append("-noaddons")
    if not o.rtx:
        args.append("-nonativeloader")
    if o.insecure:
        args.append("-insecure")
    if o.port:
        args += ["-port", str(int(o.port))]
    for part in o.extra:
        if not EXTRA_RE.match(part):
            raise ValueError(f"extra launch argument {part!r}: plain words and +/- options only")
        args.append(part)
    if not o.field or o.players > 1 or o.map is not None:
        args += ["+maxplayers", str(int(o.players))]
    if o.players > 1:
        args += ["+sv_lan", "1" if o.lan else "0"]
    if o.connect is None:
        if not o.field or options.cheats is not None:
            args += ["+sv_cheats", "1" if o.cheats else "0"]
        if o.map and not o.workshop:
            args += ["+map", o.map]
    return args


class Session:
    def __init__(self, manager: "Manager", sid: str, copy: str, root: Path, options: Options):
        self.manager, self.id, self.copy, self.root = manager, sid, copy, root
        self.options = options.resolved()
        self.is_field = bool(options.field or mcp_copies.is_field(root))
        self.attached = False
        stamp = now().replace(":", "").replace("-", "")
        self.evidence = manager.folder / "sessions" / f"{stamp}-{sid}-{copy}"
        self.token = uuid.uuid4().hex[:16]
        self.ledger = mcp_copies.Ledger(manager.folder, copy, root)
        self.console_log = root / "garrysmod" / "console.log"
        self.log_origin = 0
        self.condebug = True
        self.data = root / "garrysmod" / "data" / "gmod_mcp"
        self.live = root / "garrysmod" / "addons" / "gmod_mcp_live"
        self.live_mounted = False
        self.live_created = False
        self.bridge_loaded = False
        self.bridge_map: str | None = None
        self.bridge_boot: float | None = None
        self.mode = "starting"
        self.pid: int | None = None
        self.link: HostLink | None = None
        self.lock = threading.RLock()       # multi-step operations of one session, one at a time
        self.convars: dict[str, str] = {}   # convars this session changed through the console: name -> before
        self.modules: list[dict] = []
        self.shots = 0
        self.record: dict | None = None
        self.started = time.time()
        self.gate_cache: dict | None = None

    # ------------------------------------------------------------ start and attach

    def start(self) -> dict:
        if ps.game_processes(self.root):
            raise RuntimeError("a game of this copy is already running, not this session's: nothing was written")
        self.evidence.mkdir(parents=True, exist_ok=True)
        leftovers = None
        if self.ledger.entries():
            leftovers = self.ledger.clean(keep_into=self.evidence / "leftovers")
        if self.is_field:
            self.log_origin = self.raw_log_size()
        self.write_bridge()
        self.make_live_addon()
        visible_field = self.is_field and self.options.visible
        config = {"root": str(self.root), "evidence": str(self.evidence), "arguments": arguments(self.options),
                  "idle_seconds": self.options.idle_minutes * 60, "hang_grace": self.options.hang_grace,
                  "quit_timeout": 90, "field": self.is_field, "settings_back": not self.is_field,
                  "detach_on_eof": visible_field, "watch_health": not visible_field}
        (self.evidence / "host-config.json").write_text(json.dumps(config, indent=1), encoding="utf-8")
        command = [sys.executable, "-I", "-B", str(HERE / "mcp_host.py"), "--config", str(self.evidence / "host-config.json")]
        if not self.options.visible:
            command = [sys.executable, "-I", "-B", str(TOOLS / "lib" / "hidden_desktop.py"), "--require",
                       "--desktop", HIDDEN_DESKTOP, "--", *command]
        self.link = HostLink(command, self.evidence / "host.log", mcp_copies.REPO)
        event = self.link.wait_event(("launched", "launch_failed"), 60)
        if event is None or event.get("event") != "launched":
            self.link.close_input()
            reason = (event or {}).get("error") or "the host did not start (see host.log)"
            if self.link.process.wait(timeout=30) == 125:
                reason = "the hidden desktop could not be used (hidden_desktop.py --require)"
            raise RuntimeError(f"the game did not start: {reason}")
        self.pid = int(event["pid"])
        self.mode = "loading"
        return {"pid": self.pid, "desktop": event.get("desktop"), "arguments": config["arguments"],
                "evidence": str(self.evidence), "leftovers_cleaned": leftovers, "field": self.is_field}

    def attach(self, pid: int, mode_hint: str | None = None) -> dict:
        """Attach to an already-running Garry's Mod process without restarting it."""
        self.attached = True
        self.evidence.mkdir(parents=True, exist_ok=True)
        self.log_origin = self.raw_log_size()
        cmdline = mcp_copies.process_command_line(pid)
        self.condebug = bool(cmdline and "-condebug" in cmdline.lower())
        leftovers = None
        if self.ledger.entries():
            leftovers = self.ledger.clean(keep_into=self.evidence / "leftovers",
                                          skip_prefixes=("garrysmod/lua/bin/", "garrysmod/addons/gmod_mcp_live"))
        self.write_bridge()
        self.live_mounted = (self.live / "lua").is_dir()
        self.live_created = False
        config = {"root": str(self.root), "evidence": str(self.evidence), "attach_pid": int(pid),
                  "field": self.is_field, "settings_back": False, "detach_on_eof": True,
                  "watch_health": False, "idle_seconds": 0}
        (self.evidence / "host-config.json").write_text(json.dumps(config, indent=1), encoding="utf-8")
        command = [sys.executable, "-I", "-B", str(HERE / "mcp_host.py"), "--config", str(self.evidence / "host-config.json")]
        self.link = HostLink(command, self.evidence / "host.log", mcp_copies.REPO)
        event = self.link.wait_event(("launched", "launch_failed"), 30)
        if event is None or event.get("event") != "launched":
            self.link.close_input()
            reason = (event or {}).get("error") or "the host could not attach (see host.log)"
            raise RuntimeError(f"could not attach to pid {pid}: {reason}")
        self.pid = int(event["pid"])
        probe = self.probe_mode(mode_hint)
        return {"pid": self.pid, "desktop": event.get("desktop"), "attached": True, "field": self.is_field,
                "condebug": self.condebug, "live_addon_mounted": self.live_mounted, "probe": probe,
                "evidence": str(self.evidence), "leftovers_cleaned": leftovers}

    def probe_mode(self, mode_hint: str | None = None, timeout: float = 5.0) -> dict:
        """Detect whether an attached/visible game currently hosts a map, is on another server, or is at the menu."""
        if mode_hint in ("client", "menu"):
            self.mode = mode_hint
            return {"mode": self.mode, "hint": True}
        previous = self.mode
        offset = self.log_size()
        self.mode = "singleplayer"
        hello = self.call("server", "Hello", timeout=timeout)
        if self.log_size() > 0:
            self.condebug = True
        if hello.get("ok") and isinstance(hello.get("value"), dict):
            info = hello["value"]
            self.bridge_loaded = True
            self.mode = "singleplayer" if info.get("singleplayer") else "listen_host"
            self.bridge_map = info.get("map") or self.bridge_map
            self.bridge_boot = info.get("boot")
            client = self.call("client", "Hello", timeout=timeout)
            return {"mode": self.mode, "server": info,
                    "client": client.get("value") if client.get("ok") else {"error": client.get("error")}}
        if mode_hint in mcp_lua.HOST_MODES:
            self.mode = mode_hint
            return {"mode": self.mode, "bridge_error": hello.get("error") or hello.get("refused")}
        refusals = refusals_in(self.log_text(offset))
        if any(item["refusal"] in ("needs_sv_cheats", "server_operator", "blocked") for item in refusals):
            self.mode = "client"
        elif previous == "client":
            self.mode = "client"
        else:
            self.mode = "menu"
        return {"mode": self.mode,
                "note": "no host server answered (main menu, loading, or connected to another server); pass "
                        "mode='client' if you are on another server, or call gmod_status after loading a map"}

    def write_bridge(self) -> None:
        for folder in (self.data, self.data / "in", self.data / "out"):
            folder.mkdir(parents=True, exist_ok=True)
        self.ledger.add("garrysmod/data/gmod_mcp")
        for realm, source in mcp_lua.bridge_sources().items():
            (self.data / f"bridge_{realm}.txt").write_text(source, encoding="utf-8")

    def make_live_addon(self) -> None:
        """garrysmod/addons/gmod_mcp_live, made before the launch so the game mounts it: the session's Lua add-on."""
        marker = self.live / ".gmod_mcp_session"
        if self.live.exists() and not marker.exists():
            raise RuntimeError(f"{self.live} exists and is not this tool's: rename it before using live add-ons")
        for folder in ("lua/autorun/server", "lua/autorun/client", "lua/gmod_mcp_live"):
            (self.live / folder).mkdir(parents=True, exist_ok=True)
        marker.write_text(self.token, encoding="utf-8")
        self.live_mounted = True
        self.live_created = True
        self.ledger.add("garrysmod/addons/gmod_mcp_live")

    # ------------------------------------------------------------ state

    def running(self) -> bool:
        return self.link is not None and self.link.process.poll() is None and self.link.event("ended") is None

    def active(self) -> bool:
        """From its creation (before its host exists) until its game has ended and the session was quit or reaped:
        what keeps the PoC lock and a copy taken."""
        return self.mode != "ended"

    def ended(self) -> bool:
        return self.link is not None and self.link.event("ended") is not None

    def strict(self) -> bool:
        """Whether console text may hold other people's words: anything but local single-player."""
        return self.mode != "singleplayer"

    def host(self, op: str, args: dict | None = None, timeout: float = 120.0):
        if self.link is None:
            raise HostError("the session has no host")
        return self.link.request(op, args, timeout)

    def send(self, commands: list[str]) -> list[bool]:
        try:
            return list(self.host("send", {"commands": commands}, timeout=60 + 20 * len(commands)).get("delivered", []))
        except HostError:
            return [False] * len(commands)

    def raw_log_size(self) -> int:
        try:
            return self.console_log.stat().st_size
        except OSError:
            return 0

    def log_size(self) -> int:
        raw = self.raw_log_size()
        if raw < self.log_origin:
            self.log_origin = 0
        size = raw - self.log_origin
        if size > 0:
            self.condebug = True
        return size

    def log_text(self, offset: int = 0) -> str:
        raw = self.raw_log_size()
        if raw < self.log_origin:
            self.log_origin = 0
        text = ps.read_shared(self.console_log, self.log_origin + max(0, offset))
        if text:
            self.condebug = True
        return text

    def saw_unknown_command(self, name: str, offset: int) -> bool:
        return any(item["refusal"] == "unknown_command" and item["name"] == name
                   for item in refusals_in(self.log_text(offset)))

    def wait_for(self, pattern: re.Pattern, count: int, timeout: float) -> bool:
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if len(pattern.findall(self.log_text())) >= count:
                return True
            if not self.running():
                return False
            time.sleep(0.5)
        return False

    def wait_quiet(self, seconds: float, limit: float) -> bool:
        deadline, size, since = time.monotonic() + limit, -1, time.monotonic()
        while time.monotonic() < deadline and self.running():
            current = self.log_size()
            if current != size:
                size, since = current, time.monotonic()
            elif time.monotonic() - since >= seconds:
                return True
            time.sleep(0.5)
        return False

    def wait_map_bridge(self, previous_boot: float | None, timeout: float) -> bool:
        """Wait for a hosted map load through the server bridge when -condebug is unavailable."""
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline and self.running():
            prev_mode = self.mode
            self.mode = "singleplayer"
            hello = self.call("server", "Hello", timeout=min(4.0, max(1.0, deadline - time.monotonic())))
            self.mode = prev_mode
            if hello.get("ok") and isinstance(hello.get("value"), dict):
                info = hello["value"]
                boot = info.get("boot")
                if previous_boot is None or boot != previous_boot:
                    self.bridge_loaded = True
                    self.bridge_map = info.get("map") or self.bridge_map
                    self.bridge_boot = boot
                    return True
            time.sleep(1.2)
        return False

    def maps_loaded(self) -> int:
        return len(MAP_MARKER.findall(self.log_text()))

    def wait_menu(self, timeout: float) -> bool:
        """The main menu is up: the Workshop mount that follows Steam's list (poc_session's rule), then quiet."""
        deadline = time.monotonic() + timeout
        first_seen = None
        while time.monotonic() < deadline and self.running():
            text = self.log_text()
            found = MENU_MARKER.findall(text)
            if found and first_seen is None:
                first_seen = time.monotonic()
            ready = len(found) >= 2 or (found and (int(found[0][1]) == 0 or int(found[0][0]) >= int(found[0][1]))) or \
                (found and int(found[0][0]) and not REMOUNT_MARKER.search(text) and time.monotonic() - first_seen >= ps.PARTIAL_MOUNT_GRACE)
            if ready:
                return self.wait_quiet(3, max(5.0, deadline - time.monotonic()))
            time.sleep(0.5)
        return False

    # ------------------------------------------------------------ Lua

    def lua(self, realm: str, code: str, timeout: float = 20.0, bridge: bool = False) -> dict:
        """Runs Lua in a realm by the route the session's mode allows; returns {ok, values|error, route, realm} or
        {ok: false, refused: <why>}."""
        gate = None
        if realm == "menu":
            gate = self.developer_gate()
        route, why = mcp_lua.route_for(self.mode, realm, gate)
        if route is None:
            return {"ok": False, "refused": why, "realm": realm, "mode": self.mode}
        began = time.monotonic()
        if route == "rtxdebug":
            answer = mcp_rtxdebug.call(self, "Lua.Eval", ["menu", code], timeout)
            shaped = {"ok": bool(answer.get("ok")), "route": "RTXDebug Lua.Eval", "realm": realm,
                      "seconds": round(time.monotonic() - began, 2)}
            result = answer.get("result")
            if shaped["ok"] and isinstance(result, dict):
                values = mcp_lua.decode_values(result)
                shaped.update(values=values, value=values[0] if values else None)
            elif not shaped["ok"]:
                shaped.update({key: answer[key] for key in ("error", "gate", "missing") if key in answer})
            return shaped
        request_id = mcp_lua.new_id()
        source = self.data / "in" / f"{request_id}.txt"
        result = self.data / "out" / f"{request_id}.json"
        source.parent.mkdir(parents=True, exist_ok=True)
        result.parent.mkdir(parents=True, exist_ok=True)
        source.write_text(mcp_lua.snippet(request_id, self.token, code, bridge=bridge, realm=realm), encoding="utf-8")
        offset = self.log_size()
        try:
            delivered = self.send([mcp_lua.console_line(route, request_id)])
            if not delivered or not delivered[0]:
                return {"ok": False, "error": "the game's window did not take the console command", "route": route,
                        "realm": realm}
            body = mcp_lua.wait_result(result, request_id, self.token, timeout, self.running)
            if body is None:
                answer = {"ok": False, "route": route, "realm": realm,
                          "error": f"no result in {timeout:g} s"}
                refusals = refusals_in(self.log_text(offset))
                if refusals:
                    answer["refusals"] = refusals
                if route == "lua_run_cl":
                    answer["refused"] = ("this server does not run client Lua from the console (sv_allowcslua 0); "
                                         "only its operator can change that")
                return answer
            answer = {"ok": bool(body.get("ok")), "route": route, "realm": realm,
                      "seconds": round(time.monotonic() - began, 2)}
            if body.get("ok"):
                values = mcp_lua.decode_values(body)
                answer["values"] = values
                answer["value"] = values[0] if values else None
            else:
                answer["error"] = body.get("error")
            return answer
        finally:
            for path in (source, result):
                try:
                    path.unlink()
                except OSError:
                    pass

    def call(self, realm: str, function: str, argument=None, timeout: float = 20.0) -> dict:
        """GMODMCP.<function>(argument) in the realm's bridge, loading the bridge first when it is missing."""
        if not re.fullmatch(r"[A-Z][A-Za-z]*", function):
            raise ValueError("bridge functions are capitalised names")
        literal = "util.JSONToTable(" + mcp_lua.long_string(json.dumps({"a": argument})) + ").a" \
            if argument is not None else "nil"
        answer = self.lua(realm, f"return GMODMCP.{function}({literal})", timeout=timeout, bridge=True)
        if answer.get("ok") and function != "Unload":
            self.bridge_loaded = True
            if realm == "server" and function == "Hello" and isinstance(answer.get("value"), dict):
                info = answer["value"]
                if info.get("map"):
                    self.bridge_map = info["map"]
                if "boot" in info:
                    self.bridge_boot = info["boot"]
        return answer

    # ------------------------------------------------------------ gates

    def developer_gate(self, refresh: bool = False) -> bool | None:
        if self.mode not in mcp_lua.HOST_MODES:
            return None
        if refresh or self.gate_cache is None or time.monotonic() - self.gate_cache["at"] > 20:
            status = mcp_rtxdebug.call(self, "Status", [], timeout=8)
            self.gate_cache = {"at": time.monotonic(), "status": status}
        return mcp_rtxdebug.developer_gate(self.gate_cache["status"])

    def gates(self) -> dict:
        """What this session can do and why, as the agent should hear it."""
        gates: dict = {"mode": self.mode}
        host = self.mode in mcp_lua.HOST_MODES
        gates["host_console"] = host
        gates["server_lua"] = "yes (lua_run in the host's console)" if host else \
            "no: only a game this copy hosts runs server Lua"
        if host:
            gates["client_lua"] = "yes (the host's server sends it with SendLua)"
        elif self.mode == "client":
            gates["client_lua"] = "only if this server has sv_allowcslua 1 (lua_run_cl)"
        else:
            gates["client_lua"] = "no map loaded"
        status = None
        if host:
            self.developer_gate(refresh=True)
            status = (self.gate_cache or {}).get("status")
        if isinstance(status, dict) and status.get("ok"):
            result = status.get("result") or {}
            gates["rtxdebug"] = {key: result.get(key) for key in
                                 ("single_player", "insecure_launch", "sv_cheats", "can_mutate", "can_configure_rendering")}
            gates["developer_gate"] = "open" if result.get("can_mutate") else \
                "closed: needs local single-player, -insecure and sv_cheats 1"
            gates["menu_lua"] = "yes (RTXDebug Lua.Eval)" if result.get("can_mutate") else "no: the developer gate is closed"
        else:
            gates["rtxdebug"] = None
            gates["developer_gate"] = "unavailable: " + mcp_rtxdebug.MISSING_HINT
            gates["menu_lua"] = "no: RTXDebug is not loaded"
        hello = self.call("server", "Hello", timeout=10) if host else None
        if hello and hello.get("ok") and isinstance(hello.get("value"), dict):
            info = hello["value"]
            gates["sv_cheats"] = info.get("sv_cheats")
            gates["sv_allowcslua"] = info.get("sv_allowcslua")
            gates["can_enable_cheats"] = True
            gates["humans"] = info.get("humans")
        elif self.mode == "client":
            gates["can_enable_cheats"] = False
            gates["sv_cheats"] = "the server decides; only its operator can change it"
        return gates

    # ------------------------------------------------------------ detach and quit

    def detach(self, restore: bool = True, reason: str = "gmod_detach") -> dict:
        """Disconnect without closing the game: unload bridges, restore convars, clean non-locked files."""
        with self.lock:
            if self.running() and self.mode in mcp_lua.HOST_MODES and self.bridge_loaded:
                for realm in ("client", "server"):
                    try:
                        self.call(realm, "Unload", timeout=5)
                    except Exception:  # noqa: BLE001 (best-effort cleanup before detach)
                        pass
                self.bridge_loaded = False
            commands = []
            if restore:
                commands += [f"{name} {_quote(value)}" for name, value in reversed(list(self.convars.items()))]
            record = None
            if self.running():
                try:
                    record = self.host("detach", {"reason": reason, "commands_before": commands}, timeout=30)
                except HostError as error:
                    record = {"detach_error": str(error)}
            ended = self.link.wait_event(("ended",), 15) if self.link else None
            record = (ended or {}).get("record") or record or {}
            if self.link:
                self.link.close_input()
                try:
                    self.link.process.wait(timeout=30)
                except subprocess.TimeoutExpired:
                    pass
            self.mode = "ended"
            self.record = record
            cleanup = self.cleanup(allow_while_running=True)
            return {"record": record, "cleanup": cleanup,
                    "game_left_running": bool(record.get("game_left_running", True))}

    def quit(self, restore: bool = True, reason: str = "requested") -> dict:
        if self.attached:
            return self.detach(restore=restore, reason=reason)
        with self.lock:
            commands = []
            if restore:
                commands += [f"{name} {_quote(value)}" for name, value in reversed(list(self.convars.items()))]
            record = None
            if self.running():
                try:
                    record = self.host("quit", {"reason": reason, "commands_before": commands,
                                                "settings_back": not self.is_field}, timeout=300)
                except HostError as error:
                    record = {"quit_error": str(error)}
            ended = self.link.wait_event(("ended",), 30) if self.link else None
            record = (ended or {}).get("record") or record or {}
            if self.link:
                self.link.close_input()
                try:
                    self.link.process.wait(timeout=60)
                except subprocess.TimeoutExpired:
                    pass
            self.mode = "ended"
            self.record = record
            cleanup = self.cleanup()
            return {"record": record, "cleanup": cleanup}

    def cleanup(self, allow_while_running: bool = False) -> dict:
        """Removes what this session put in the copy (kept in the evidence first: the live add-on, screenshots).
        When `allow_while_running` is true (detach), removes temporary data/screenshot files while leaving loaded
        modules and mounted live add-ons in the ledger for cleanup once the game exits."""
        if ps.game_processes(self.root):
            if not allow_while_running:
                return {"removed": [], "failed": [{"path": "*", "error": "a game of this copy still runs"}]}
            return self.ledger.clean(keep_into=self.evidence / "kept",
                                     skip_prefixes=("garrysmod/lua/bin/", "garrysmod/addons/gmod_mcp_live"))
        return self.ledger.clean(keep_into=self.evidence / "kept")

    def summary(self) -> dict:
        return {"session": self.id, "copy": self.copy, "root": str(self.root), "pid": self.pid, "mode": self.mode,
                "running": self.running(), "attached": self.attached, "field": self.is_field,
                "condebug": self.condebug, "live_addon_mounted": self.live_mounted, "map": self.current_map(),
                "evidence": str(self.evidence), "uptime_seconds": round(time.time() - self.started),
                "options": asdict(self.options)}

    def current_map(self) -> str | None:
        found = re.findall(r"(?m)^Map: ([A-Za-z0-9_\-]+)\s*$", self.log_text())
        return found[-1] if found else self.bridge_map


def _quote(value: str) -> str:
    return '"' + str(value).replace('"', "") + '"'


class Manager:
    """The server's sessions and the shared PoC lock (held while any session runs)."""

    def __init__(self, folder: Path | None = None):
        self.main = mcp_copies.main_checkout()
        self.folder = folder or mcp_copies.state_folder(self.main)
        self.folder.mkdir(parents=True, exist_ok=True)
        self.sessions: dict[str, Session] = {}
        self.lock = threading.RLock()
        self.poc_lock = mcp_copies.PocLock(mcp_copies.lock_path(self.main))
        self.lock_wait = threading.Lock()   # one thread at a time waits for the PoC lock
        self.serial = 0
        self.stopping = threading.Event()
        threading.Thread(target=self._reap_loop, name="session-reaper", daemon=True).start()

    def _reap_loop(self) -> None:
        while not self.stopping.wait(5):
            try:
                self.reap()
            except Exception:  # noqa: BLE001 (the next round tries again)
                pass

    def reap(self) -> list[str]:
        """Sessions whose game ended by itself (idle, crash, a quit typed elsewhere): the host is told to leave, what
        the session put in the copy is removed, and the lock goes when no game is left."""
        reaped = []
        with self.lock:
            sessions = list(self.sessions.values())
        for session in sessions:
            if session.record is None and session.link is not None and session.ended():
                with session.lock:
                    if session.record is None:
                        session.record = (session.link.event("ended") or {}).get("record") or {}
                        session.mode = "ended"
                        session.link.close_input()
                        try:
                            session.link.process.wait(timeout=60)
                        except subprocess.TimeoutExpired:
                            pass
                        session.cleanup()
                        reaped.append(session.id)
        self.release_if_idle()
        return reaped

    def games_running(self) -> bool:
        return any(ps.game_processes(root) for root in mcp_copies.known_copies(self.main).values()
                   if not mcp_copies.is_field(root) and (root / "garrysmod").is_dir())

    def create(self, copy: str, root: Path, options: Options, lock_wait: float, cancelled=lambda: False) -> Session:
        """A new session with the PoC lock taken. The wait for the lock ends when the server is ending or the call is
        cancelled (`cancelled()`), so no game starts for a client that has gone."""
        with self.lock:
            if self.stopping.is_set():
                raise RuntimeError("the server is ending: no new game")
            for session in self.sessions.values():
                if session.active() and mcp_copies._same(session.root, root):
                    raise RuntimeError(f"session {session.id} already runs a game of this copy")
            # Registered before the wait, so the reaper cannot release a lock taken for it in between.
            self.serial += 1
            session = Session(self, f"s{self.serial}", copy, root, options)
            self.sessions[session.id] = session
        # Waiting for the PoC lock may take minutes: never while holding the manager's own lock, which every tool
        # call and the reaper need.
        stop = lambda: self.stopping.is_set() or cancelled()  # noqa: E731
        try:
            with self.lock_wait:
                if not self.poc_lock.held:
                    self.poc_lock.acquire(lock_wait, self.games_running, stop)
            if stop():
                raise RuntimeError("the server is ending or the call was cancelled: no game started")
        except BaseException:
            session.mode = "ended"
            self.discard(session)
            raise
        return session

    def discard(self, session: Session) -> None:
        """A session whose game never started: forgotten, and the lock released when no game is left."""
        session.mode = "ended"
        with self.lock:
            self.sessions.pop(session.id, None)
        self.release_if_idle()

    def get(self, sid: str | None) -> Session:
        with self.lock:
            if sid:
                if sid not in self.sessions:
                    raise KeyError(f"no session {sid}")
                return self.sessions[sid]
            live = [session for session in self.sessions.values() if session.running()]
            if len(live) == 1:
                return live[0]
            if not live:
                raise KeyError("no game is running: start one with gmod_start")
            raise KeyError("several games run: name the session (" + ", ".join(s.id for s in live) + ")")

    def release_if_idle(self) -> None:
        with self.lock:
            if self.poc_lock.held and not any(session.active() for session in self.sessions.values()):
                self.poc_lock.release()

    def shutdown(self) -> None:
        """The server is ending: every host gets EOF and quits its game itself; the lock goes once they have."""
        self.stopping.set()
        with self.lock:
            sessions = list(self.sessions.values())
        for session in sessions:
            if session.link:
                session.link.close_input()
        deadline = time.monotonic() + 120
        for session in sessions:
            if session.link:
                try:
                    session.link.process.wait(timeout=max(1, deadline - time.monotonic()))
                except subprocess.TimeoutExpired:
                    pass
            allow_running = session.attached or (session.is_field and session.options.visible)
            if allow_running or not ps.game_processes(session.root):
                session.cleanup(allow_while_running=allow_running)
                session.mode = "ended"
        self.release_if_idle()
