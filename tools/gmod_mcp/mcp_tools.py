"""The GMod MCP server's tools: their schemas, descriptions and handlers.

Every handler takes (context, arguments) and returns a plain value (sent as JSON text) or a tool_result. Refusals
are answers, not exceptions: they say which gate refused and whether the player could open it. Drives test copies by
default, and the user's own field game (start or attach) when allow_field=true is passed on request (ADR 0795). See
mcp_tools.py.md for the list and README.md for how an agent uses them.
"""
from __future__ import annotations

import io
import json
import re
import time
from pathlib import Path

import mcp_copies
import mcp_lua
import mcp_modules
import mcp_protocol as proto
import mcp_rtxdebug
import mcp_session

S = proto.schema
HOST_MODES = mcp_lua.HOST_MODES
VEC = {"type": "array", "items": {"type": "number"}, "minItems": 3, "maxItems": 3}
SESSION = {"type": "string", "description": "The session id gmod_start or gmod_attach returned; optional while one game runs."}
TEXT_LIMIT = 60000


class ToolError(Exception):
    def __init__(self, message: str, data: dict | None = None):
        super().__init__(message)
        self.data = data or {}


# ---------------------------------------------------------------- helpers

def session_of(ctx, args) -> mcp_session.Session:
    try:
        session = ctx.manager.get(args.get("session"))
    except KeyError as error:
        raise ToolError(str(error.args[0] if error.args else error)) from None
    if session.ended() or not session.running():
        record = (session.link.event("ended") or {}).get("record") if session.link else None
        raise ToolError(f"session {session.id}'s game has ended", {"record": _record_summary(record or session.record)})
    return session


def need_host(session, what: str) -> None:
    if session.mode not in HOST_MODES:
        hint = {"client": "this game is on another server, where only its operator runs server Lua",
                "menu": "no map is loaded (gmod_map)", "loading": "a map is still loading (gmod_wait)"}.get(session.mode, "")
        raise ToolError(f"{what} needs a game this copy hosts (single-player or a listen server)"
                        + (f": {hint}" if hint else ""), {"mode": session.mode})


def bridge(session, realm: str, function: str, argument=None, timeout: float = 20.0):
    answer = session.call(realm, function, argument, timeout)
    if not answer.get("ok"):
        raise ToolError(answer.get("refused") or answer.get("error") or "the bridge did not answer",
                        {key: value for key, value in answer.items() if key not in ("ok",)})
    return answer.get("value")


def _record_summary(record) -> dict | None:
    if not isinstance(record, dict):
        return None
    keys = ("normal_quit", "attached", "field", "detached", "game_left_running", "config_backup",
            "quit", "quit_reason", "exit", "exit_hex", "exit_name", "failed", "settings_back",
            "crash_reports", "declined_crash_prompts", "error_window", "device_lost", "terminated_processes",
            "terminated_helpers", "not_ours", "finished")
    return {key: record[key] for key in keys if key in record}


def clamp(value, low, high, default):
    try:
        return max(low, min(high, type(default)(value)))
    except (TypeError, ValueError):
        return default


def finish_map(session, ctx=None) -> dict:
    """After a map has loaded: quiet console, then the server bridge says what kind of game this is."""
    session.wait_quiet(4, 60)
    if session.mode == "client":
        return {"mode": "client"}
    # This copy hosts the game (it loaded a map itself): provisional until the server bridge says which kind.
    session.mode = "singleplayer" if session.options.players == 1 else "listen_host"
    hello = session.call("server", "Hello", timeout=20)
    if hello.get("ok") and isinstance(hello.get("value"), dict):
        info = hello["value"]
        session.mode = "singleplayer" if info.get("singleplayer") else "listen_host"
        client = session.call("client", "Hello", timeout=15)
        return {"mode": session.mode, "server": info,
                "client": client.get("value") if client.get("ok") else {"error": client.get("error")}}
    session.mode = "singleplayer" if session.options.players == 1 else "listen_host"
    return {"mode": session.mode, "bridge_error": hello.get("error") or hello.get("refused")}


def bring_up(session, seconds: float, ctx=None) -> dict:
    """Waits for what the session was started or sent for: a map (count), the menu, or a server to join."""
    deadline = time.monotonic() + seconds
    pending = getattr(session, "pending", None) or {}
    kind = pending.get("kind")
    if kind == "menu_then":
        ctx and ctx.progress("waiting for the main menu")
        if not session.wait_menu(max(1.0, deadline - time.monotonic())):
            return {"ready": False, "waiting_for": "the main menu"}
        command = pending["command"]
        if not session.send([command])[0]:
            return {"ready": False, "error": f"the game did not take '{command}'"}
        session.pending = {"kind": "map", "count": session.maps_loaded() + 1, "client": pending.get("client")}
        pending = session.pending
        kind = "map"
    if kind == "map":
        ctx and ctx.progress("waiting for the map")
        remaining = max(1.0, deadline - time.monotonic())
        if not session.condebug and not pending.get("client"):
            loaded = session.wait_map_bridge(pending.get("previous_boot"), remaining)
        else:
            loaded = session.wait_for(mcp_session.MAP_MARKER, pending["count"], remaining)
        if not loaded:
            return {"ready": False, "waiting_for": "the map"}
        session.mode = "client" if pending.get("client") else "loading"
        session.pending = None
        ctx and ctx.progress("the map is up: loading the bridge")
        return {"ready": True, **finish_map(session, ctx)}
    if kind == "menu":
        if not session.wait_menu(max(1.0, deadline - time.monotonic())):
            return {"ready": False, "waiting_for": "the main menu"}
        session.mode, session.pending = "menu", None
        return {"ready": True, "mode": "menu"}
    return {"ready": True, "mode": session.mode}


# ---------------------------------------------------------------- lifecycle

def t_copies(ctx, args):
    lock = ctx.manager.poc_lock
    copies = {}
    for name, root in mcp_copies.known_copies(ctx.manager.main).items():
        copies[name] = mcp_copies.describe(root) if (root / "garrysmod").is_dir() else {"root": str(root), "missing": True}
    return {"copies": copies, "lock": {"path": str(lock.path), "held_by_this_server": lock.held,
                                       "holder": None if lock.held else lock.holder()},
            "note": "test copies run directly; 'field' (your own game) requires allow_field=true on gmod_start or "
                    "gmod_attach when the user asked in this conversation. Add more copies in out/gmod_mcp/copies.json."}


def t_start(ctx, args):
    allow_field = bool(args.get("allow_field", False))
    try:
        name, root = mcp_copies.resolve(args.get("copy"), args.get("root"), ctx.manager.main, allow_field=allow_field)
    except ValueError as error:
        raise ToolError(str(error)) from None
    is_field = mcp_copies.is_field(root)
    connect = args.get("connect")
    if connect is not None and not re.fullmatch(r"[A-Za-z0-9.\-]+(:\d{1,5})?", connect):
        raise ToolError("connect is host[:port]")
    visible = bool(args["visible"]) if "visible" in args else is_field
    workshop = bool(args["workshop"]) if "workshop" in args else is_field
    map_name = args["map"] if "map" in args else (None if is_field else "gm_construct")
    keep_display = is_field and visible and "width" not in args and "height" not in args
    idle_minutes = clamp(args.get("idle_minutes", 0.0 if is_field else 30.0),
                         0.0 if is_field else 2.0, 240.0, 0.0 if is_field else 30.0)
    options = mcp_session.Options(
        map=map_name, players=clamp(args.get("players", 1), 1, 128, 1), connect=connect,
        rtx=args.get("rtx", True), workshop=workshop, insecure=args.get("insecure"),
        cheats=args.get("cheats"), lan=args.get("lan", True), port=args.get("port"),
        visible=visible, width=clamp(args.get("width", 1280), 640, 3840, 1280),
        height=clamp(args.get("height", 720), 480, 2160, 720), idle_minutes=idle_minutes,
        field=is_field, keep_display=keep_display, extra=list(args.get("extra") or []))
    if options.map is not None and not re.fullmatch(r"[A-Za-z0-9_\-]{1,64}", options.map):
        raise ToolError("map is a map's file name without .bsp")
    try:
        mcp_session.arguments(options)
    except ValueError as error:
        raise ToolError(str(error)) from None
    holder = None if ctx.manager.poc_lock.held else ctx.manager.poc_lock.holder()
    if holder:
        ctx.progress(f"waiting for the PoC lock, held by {holder.get('task', 'another task')}")
    cancelled = getattr(ctx, "cancelled", None)
    try:
        session = ctx.manager.create(name, root, options, clamp(args.get("lock_wait_seconds", 60), 0, 3600, 60.0),
                                     cancelled=(cancelled.is_set if cancelled is not None else (lambda: False)))
    except mcp_copies.LockBusy as busy:
        raise ToolError("the shared PoC lock (out/r10/poc.lock) is held by another task: wait for it or ask its "
                        "owner; it is never taken from another task", {"holder": busy.holder}) from None
    except RuntimeError as error:
        raise ToolError(str(error)) from None
    ctx.progress("launching the game")
    try:
        if ctx.manager.stopping.is_set() or (cancelled is not None and cancelled.is_set()):
            raise RuntimeError("the server is ending or the call was cancelled")
        started = session.start()
    except Exception as error:  # noqa: BLE001
        if not mcp_session.ps.game_processes(root):
            session.cleanup()   # what start wrote into the copy (the bridge files, the live add-on)
        ctx.manager.discard(session)
        raise ToolError(f"the game did not start: {error}") from None
    o = session.options
    if o.connect:
        session.pending = {"kind": "menu_then", "command": f"connect {o.connect}", "client": True}
    elif o.map and o.workshop:
        session.pending = {"kind": "menu_then", "command": f"map {o.map}"}
    elif o.map:
        session.pending = {"kind": "map", "count": 1}
    else:
        session.pending = {"kind": "menu"}
    state = bring_up(session, clamp(args.get("wait_seconds", 300), 5, 900, 300.0), ctx)
    next_hint = "gmod_wait until the map loads" if not state.get("ready") else (
        "gmod_map to load a map, gmod_screenshot to look, or gmod_detach to leave your game running"
        if is_field and state.get("mode") == "menu" else
        "gmod_screenshot to look, gmod_world for the player and what is around")
    return {"session": session.id, "copy": name, "field": is_field, "pid": started["pid"], "desktop": started["desktop"],
            "state": state, "evidence": started["evidence"], "arguments": started["arguments"],
            "leftovers_cleaned": started.get("leftovers_cleaned"), "next": next_hint}


def _resolve_attach_target(ctx, args) -> tuple[str, Path]:
    allow_field = bool(args.get("allow_field", False))
    if args.get("copy") or args.get("root"):
        try:
            return mcp_copies.resolve(args.get("copy"), args.get("root"), ctx.manager.main, allow_field=allow_field)
        except ValueError as error:
            raise ToolError(str(error)) from None
    copies = mcp_copies.known_copies(ctx.manager.main)
    running_allowed: list[tuple[str, Path, list[int]]] = []
    running_field: list[tuple[str, Path, list[int]]] = []
    for name, root in copies.items():
        if not (root / "garrysmod").is_dir():
            continue
        mains = mcp_copies.main_game_pids(root)
        if not mains:
            continue
        if mcp_copies.is_field(root):
            running_field.append((name, root, mains))
            if allow_field:
                running_allowed.append((name, root, mains))
        else:
            running_allowed.append((name, root, mains))
    if len(running_allowed) == 1:
        return running_allowed[0][0], running_allowed[0][1]
    if len(running_allowed) > 1:
        names = [f"{name} (pids {pids})" for name, _, pids in running_allowed]
        raise ToolError("several running games found: pass copy (" + ", ".join(names) + ")")
    if running_field and not allow_field:
        name, _, pids = running_field[0]
        raise ToolError(f"only the field install ('{name}', pids {pids}) is running: pass copy='field' and "
                        "allow_field=true if the user explicitly asked to attach to their own game")
    raise ToolError("no running Garry's Mod window found: launch one from Steam or start a copy with gmod_start")


def t_attach(ctx, args):
    name, root = _resolve_attach_target(ctx, args)
    is_field = mcp_copies.is_field(root)
    try:
        pid = mcp_copies.find_main_pid(root, args.get("pid"))
    except ValueError as error:
        raise ToolError(str(error)) from None
    mode = args.get("mode", "auto")
    mode_hint = None if mode == "auto" else mode
    holder = None if ctx.manager.poc_lock.held else ctx.manager.poc_lock.holder()
    if holder:
        ctx.progress(f"waiting for the PoC lock, held by {holder.get('task', 'another task')}")
    cancelled = getattr(ctx, "cancelled", None)
    options = mcp_session.Options(map=None, visible=True, workshop=True, idle_minutes=0.0, field=is_field, keep_display=True)
    try:
        session = ctx.manager.create(name, root, options, clamp(args.get("lock_wait_seconds", 60), 0, 3600, 60.0),
                                     cancelled=(cancelled.is_set if cancelled is not None else (lambda: False)))
    except mcp_copies.LockBusy as busy:
        raise ToolError("the shared PoC lock (out/r10/poc.lock) is held by another task: wait for it or ask its "
                        "owner; it is never taken from another task", {"holder": busy.holder}) from None
    except RuntimeError as error:
        raise ToolError(str(error)) from None
    ctx.progress(f"attaching to {name} (pid {pid})")
    try:
        if ctx.manager.stopping.is_set() or (cancelled is not None and cancelled.is_set()):
            raise RuntimeError("the server is ending or the call was cancelled")
        attached = session.attach(pid, mode_hint=mode_hint)
    except Exception as error:  # noqa: BLE001
        session.cleanup(allow_while_running=True)
        ctx.manager.discard(session)
        raise ToolError(f"could not attach: {error}") from None
    answer = {"session": session.id, "copy": name, "field": is_field, "attached": True, "pid": attached["pid"],
              "mode": session.mode, "map": session.current_map(), "condebug": session.condebug,
              "live_addon_mounted": session.live_mounted, "probe": attached["probe"],
              "evidence": attached["evidence"], "leftovers_cleaned": attached.get("leftovers_cleaned"),
              "next": "gmod_screenshot to look, gmod_world/gmod_lua to interact, gmod_detach to disconnect without closing the game"}
    if not session.condebug:
        answer["condebug_note"] = ("game started without -condebug: console.log is unavailable, so gmod_console_read "
                                   "will be empty. Add -condebug to Steam launch options for console reading; "
                                   "screenshots, Lua, world, player and NPC tools work without it.")
    return answer


def t_detach(ctx, args):
    try:
        session = ctx.manager.get(args.get("session"))
    except KeyError as error:
        raise ToolError(str(error.args[0])) from None
    ctx.progress("detaching from the game")
    result = session.detach(restore=args.get("restore", True), reason="gmod_detach")
    ctx.manager.release_if_idle()
    return {"session": session.id, "detached": True, "game_left_running": result["game_left_running"],
            "record": _record_summary(result["record"]), "cleanup": result["cleanup"],
            "evidence": str(session.evidence), "lock_released": not ctx.manager.poc_lock.held}


def t_wait(ctx, args):
    session = session_of(ctx, args)
    seconds = clamp(args.get("seconds", 120), 1, 900, 120.0)
    until = args.get("until", "map")
    if until == "map":
        if not getattr(session, "pending", None):
            session.pending = {"kind": "map", "count": max(1, session.maps_loaded())}
        return bring_up(session, seconds, ctx)
    if until == "menu":
        return {"ready": session.wait_menu(seconds)}
    if until == "quiet":
        return {"quiet": session.wait_quiet(clamp(args.get("quiet_seconds", 5), 1, 60, 5.0), seconds)}
    if until == "console":
        pattern = args.get("pattern")
        if not pattern:
            raise ToolError("until=console needs a pattern (a regular expression)")
        try:
            regex = re.compile(pattern)
        except re.error as error:
            raise ToolError(f"pattern: {error}") from None
        offset = session.log_size()
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline and session.running():
            lines, _ = mcp_session.filter_lines(session.log_text(offset), session.strict())
            hits = [line for line in lines if regex.search(line)]
            if hits:
                return {"matched": True, "lines": hits[:20]}
            time.sleep(0.5)
        return {"matched": False}
    if until == "exit":
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline and session.running():
            time.sleep(1)
        return {"exited": not session.running()}
    raise ToolError("until is map, menu, quiet, console or exit")


def t_status(ctx, args):
    session = session_of(ctx, args)
    if args.get("gates", True) and (getattr(session, "attached", False) or getattr(session, "is_field", False)):
        if session.mode in ("menu", "client"):
            session.probe_mode(timeout=2.5)
    state = session.summary()
    try:
        state["host"] = session.host("state", timeout=20)
    except mcp_session.HostError as error:
        state["host"] = {"error": str(error)}
    if args.get("gates", True) and session.mode not in ("loading", "starting"):
        state["gates"] = session.gates()
    state["convars_changed"] = session.convars
    state["modules"] = session.modules
    return state


def t_quit(ctx, args):
    try:
        session = ctx.manager.get(args.get("session"))
    except KeyError as error:
        raise ToolError(str(error.args[0])) from None
    attached = getattr(session, "attached", False)
    ctx.progress("detaching from the game" if attached else "quitting the game")
    result = session.quit(restore=args.get("restore", True), reason="gmod_quit")
    ctx.manager.release_if_idle()
    answer = {"session": session.id, "record": _record_summary(result["record"]), "cleanup": result["cleanup"],
              "evidence": str(session.evidence), "lock_released": not ctx.manager.poc_lock.held}
    if attached:
        answer["detached"] = True
        answer["game_left_running"] = result.get("game_left_running", True)
    return answer


def t_map(ctx, args):
    session = session_of(ctx, args)
    with session.lock:
        if args.get("disconnect"):
            delivered = session.send(["disconnect"])
            session.mode, session.pending = "menu", None
            return {"delivered": delivered[0], "mode": "menu"}
        if args.get("connect"):
            address = args["connect"]
            if not re.fullmatch(r"[A-Za-z0-9.\-]+(:\d{1,5})?", address):
                raise ToolError("connect is host[:port]")
            count = session.maps_loaded() + 1
            if not session.send([f"connect {address}"])[0]:
                raise ToolError("the game did not take the connect command")
            session.mode, session.pending = "loading", {"kind": "map", "count": count, "client": True}
        else:
            name = args.get("map")
            if not name or not re.fullmatch(r"[A-Za-z0-9_\-]{1,64}", name):
                raise ToolError("give map, connect or disconnect")
            count = session.maps_loaded() + 1
            previous_boot = getattr(session, "bridge_boot", None)
            if not session.send([f"map {name}"])[0]:
                raise ToolError("the game did not take the map command")
            session.mode, session.pending = "loading", {"kind": "map", "count": count, "previous_boot": previous_boot}
        return bring_up(session, clamp(args.get("wait_seconds", 240), 5, 900, 240.0), ctx)


# ---------------------------------------------------------------- looking

def t_screenshot(ctx, args):
    session = session_of(ctx, args)
    host = session.mode in HOST_MODES
    hide = args.get("hide_hud", True)
    camera = args.get("camera")
    quality = clamp(args.get("quality", 85), 30, 100, 85)
    method = args.get("method", "auto")
    notes = []
    with session.lock:
        if camera:
            need_host(session, "a held camera")
            bridge(session, "client", "View", dict(camera, hide_hud=hide))
        elif hide and host:
            bridge(session, "client", "HideHUD", True)
        elif hide:
            notes.append("the HUD shows: hiding it on another server would need client Lua")
        data, details = None, {}
        try:
            time.sleep(clamp(args.get("settle_seconds", 0.4), 0, 10, 0.4))
            if method in ("auto", "jpeg"):
                data, details = _jpeg(session, quality)
                if data is None and method == "jpeg":
                    raise ToolError("the game's jpeg capture did not arrive", details)
            if data is None:
                session.shots += 1
                target = session.evidence / "shots" / f"window-{session.shots}.png"
                try:
                    captured = session.host("capture", {"path": str(target)}, timeout=30)
                except mcp_session.HostError as error:
                    raise ToolError(f"window capture failed: {error}", details) from None
                if captured.get("black"):
                    raise ToolError("the window capture is black (a game without RTX on the hidden desktop draws "
                                    "nothing there): use method jpeg", {"jpeg": details, "window": captured})
                data, details = target.read_bytes(), dict(captured, method="window (PrintWindow)")
        finally:
            try:
                if camera:
                    bridge(session, "client", "ViewOff")
                elif hide and host:
                    bridge(session, "client", "HideHUD", False)
            except ToolError as error:
                notes.append(f"restoring the view: {error}")
    mime = "image/png" if data[:4] == b"\x89PNG" else "image/jpeg"
    data, mime, scaled = _scale(data, mime, clamp(args.get("max_width", 1280), 160, 3840, 1280))
    details.update(bytes=len(data), mime=mime, scaled=scaled)
    if notes:
        details["notes"] = notes
    return proto.tool_result([proto.image(data, mime), proto.text(proto.as_text(details))])


def _jpeg(session, quality: int):
    """The game's own capture: `jpeg <name> <quality>` writes garrysmod/screenshots/<name>.jpg after the frame."""
    folder = session.root / "garrysmod" / "screenshots"
    session.shots += 1
    name = f"gmod_mcp_{session.id}_{session.shots}"
    before = {path.name for path in folder.glob("*.jpg")} if folder.is_dir() else set()
    session.ledger.add(f"garrysmod/screenshots/{name}.jpg")
    sent_at = time.time()
    if not session.send([f"jpeg {name} {quality}"])[0]:
        return None, {"jpeg": "the game did not take the jpeg command"}
    deadline = time.monotonic() + 15
    path, last = None, -1
    while time.monotonic() < deadline and session.running():
        candidates = [folder / f"{name}.jpg"] if (folder / f"{name}.jpg").exists() else \
            [p for p in folder.glob("*.jpg") if p.name not in before and p.stat().st_mtime >= sent_at - 1] if folder.is_dir() else []
        if candidates:
            path = candidates[0]
            size = path.stat().st_size
            if size > 0 and size == last:
                break
            last = size
        time.sleep(0.25)
    if path is None or not path.exists():
        return None, {"jpeg": "no file in garrysmod/screenshots within 15 s"}
    data = path.read_bytes()
    kept = session.evidence / "shots" / path.name
    kept.parent.mkdir(parents=True, exist_ok=True)
    kept.write_bytes(data)
    try:
        path.unlink()
    except OSError:
        pass
    return data, {"method": "jpeg (the game's own capture)", "file": str(kept)}


def _scale(data: bytes, mime: str, max_width: int):
    try:
        from PIL import Image
    except ImportError:
        return data, mime, False
    picture = Image.open(io.BytesIO(data))
    if picture.width <= max_width:
        return data, mime, False
    height = round(picture.height * max_width / picture.width)
    picture = picture.convert("RGB").resize((max_width, height), Image.LANCZOS)
    out = io.BytesIO()
    picture.save(out, format="JPEG", quality=85)
    return out.getvalue(), "image/jpeg", True


def t_console_read(ctx, args):
    session = session_of(ctx, args)
    since = args.get("since", "last")
    size = session.log_size()
    if since == "start":
        offset = 0
    elif since == "last":
        offset = getattr(session, "read_cursor", 0)
    else:
        offset = clamp(since, 0, size, 0)
    text = session.log_text(offset)
    lines, withheld = mcp_session.filter_lines(text, session.strict())
    if args.get("grep"):
        try:
            regex = re.compile(args["grep"])
        except re.error as error:
            raise ToolError(f"grep: {error}") from None
        lines = [line for line in lines if regex.search(line)]
    limit = clamp(args.get("max_lines", 200), 1, 2000, 200)
    session.read_cursor = offset + len(text.encode("utf-8"))
    answer = {"lines": lines[-limit:], "total_lines": len(lines), "next": session.read_cursor}
    if not getattr(session, "condebug", True) and size == 0:
        answer["condebug"] = False
        answer["note"] = ("this game was started without -condebug, so console.log has no output; add -condebug to "
                          "Steam launch options for console reading")
    if withheld:
        answer["withheld"] = (f"{withheld} line(s) withheld: in multiplayer the console holds other players' chat and "
                              "ids, so only engine lines about this session's commands and tool markers are read")
    return answer


def t_world(ctx, args):
    session = session_of(ctx, args)
    need_host(session, "the world view")
    return bridge(session, "server", "World", {key: args[key] for key in ("radius", "limit", "classes", "center") if key in args})


def t_events(ctx, args):
    session = session_of(ctx, args)
    need_host(session, "the event log")
    return bridge(session, "server", "Events", {key: args[key] for key in ("since", "limit", "types") if key in args})


def t_rtxdebug(ctx, args):
    session = session_of(ctx, args)
    method = args["method"]
    if not mcp_rtxdebug.METHOD_RE.match(method):
        raise ToolError("method is Status, RestoreAll or <Section>.<Function> (see the debug module's README)")
    answer = mcp_rtxdebug.call(session, method, list(args.get("args") or []), clamp(args.get("timeout", 20), 1, 120, 20.0))
    answer["read_only"] = method in mcp_rtxdebug.READ_ONLY
    return answer


def t_probe(ctx, args):
    session = session_of(ctx, args)
    need_host(session, "rtx_agent's probes")
    probe = args["probe"]
    if probe == "health":
        answer = session.lua("client", "if not RTXAgent then return nil, 'rtx_agent is not loaded (an RTX start "
                                       "with the package add-ons)' end return RTXAgent.Health()", timeout=30)
        if not answer.get("ok"):
            raise ToolError(answer.get("error") or answer.get("refused") or "no answer", answer)
        if answer.get("value") is None and len(answer.get("values") or []) > 1:
            raise ToolError(str(answer["values"][1]))
        return answer.get("value")
    seconds = clamp(args.get("seconds", 10), 1, 300, 10.0)
    rounds = clamp(args.get("rounds", 3), 1, 50, 3)
    session.shots += 1
    name = f"mcp_{session.id}_{session.shots}"
    command = {"frames": f"rtx_agent_frames {seconds:g} {name}", "profile": f"rtx_agent_profile {seconds:g} {name}",
               "exercise": f"rtx_agent_exercise {rounds} {name}"}.get(probe)
    if command is None:
        raise ToolError("probe is health, frames, profile or exercise")
    path = session.root / "garrysmod" / "data" / "rtx_agent" / f"{name}.json"
    session.ledger.add(f"garrysmod/data/rtx_agent/{name}.json")
    offset = session.log_size()
    if not session.send([command])[0]:
        raise ToolError("the game did not take the command")
    marker = re.compile(r"(?m)^\[RTXAgent\] DONE " + re.escape(name) + r"\s*$")
    deadline = time.monotonic() + (seconds if probe != "exercise" else rounds * 8) + 40
    while time.monotonic() < deadline and session.running():
        ready = path.exists() and (not getattr(session, "condebug", True) or marker.search(session.log_text(offset)))
        if ready:
            try:
                value = json.loads(path.read_text(encoding="utf-8"))
            except ValueError:
                time.sleep(0.2)
                continue
            path.unlink(missing_ok=True)
            return value
        if session.saw_unknown_command(command.split()[0], offset):
            raise ToolError("rtx_agent is not loaded: it runs only in an RTX start with the package's add-ons")
        time.sleep(0.5)
    raise ToolError(f"no result from {probe} in time")


# ---------------------------------------------------------------- acting

def _gate_hints(session, refusals: list[dict]) -> None:
    host = session.mode in HOST_MODES
    for item in refusals:
        if item["refusal"] == "needs_sv_cheats":
            item["gate"] = "sv_cheats"
            item["you_can_change_it"] = host
            item["how"] = ("you host this game: gmod_convar set sv_cheats 1 opens it (on a listen server, for every "
                           "player)") if host else "only this server's operator can set sv_cheats 1: reported, not done"
        elif item["refusal"] == "server_operator":
            item["gate"] = "the server's operator"
            item["you_can_change_it"] = host
        elif item["refusal"] == "blocked":
            item["gate"] = "GMod blocks this command from this console or from Lua"


def t_console(ctx, args):
    session = session_of(ctx, args)
    commands = [str(command) for command in args["commands"]]
    for command in commands:
        if "\n" in command or "\r" in command or len(command) > 500:
            raise ToolError("one console line per command, at most 500 characters")
    with session.lock:
        offset = session.log_size()
        maps = session.maps_loaded()
        delivered = session.send(commands)
        time.sleep(clamp(args.get("wait_seconds", 1.0), 0, 30, 1.0))
        text = session.log_text(offset)
        for command, ok in zip(commands, delivered):
            verb = command.strip().split(" ", 1)[0].lower()
            if ok and verb in ("map", "changelevel"):
                session.mode, session.pending = "loading", {"kind": "map", "count": maps + 1}
            elif ok and verb == "connect":
                session.mode, session.pending = "loading", {"kind": "map", "count": maps + 1, "client": True}
            elif ok and verb == "disconnect":
                session.mode, session.pending = "menu", None
    refusals = mcp_session.refusals_in(text)
    _gate_hints(session, refusals)
    lines, withheld = mcp_session.filter_lines(text, session.strict())
    answer = {"delivered": delivered, "refusals": refusals, "output": lines[-80:]}
    if withheld:
        answer["withheld_lines"] = withheld
    if session.mode == "loading":
        answer["next"] = "a map is loading: gmod_wait until=map"
    return answer


def t_lua(ctx, args):
    session = session_of(ctx, args)
    answer = session.lua(args.get("realm", "server"), args["code"], clamp(args.get("timeout", 20), 1, 300, 20.0))
    if answer.get("refused") and not answer.get("ok"):
        answer["gate"] = "route"
    return answer


def _convar_values(session, names: list[str]) -> dict:
    """name -> {value, default, cheat, replicated, ...} from the bridges (host) or the console's own answer."""
    found: dict = {}
    if session.mode in HOST_MODES:
        for realm in ("server", "client"):
            missing = [name for name in names if name not in found]
            if not missing:
                break
            try:
                value = bridge(session, realm, "ConVars", missing)
            except ToolError:
                continue
            for item in (value or {}).get("convars", []):
                if not item.get("missing"):
                    item["realm"] = realm
                    found[item["name"].lower()] = item
    missing = [name for name in names if name.lower() not in found]
    if missing:
        offset = session.log_size()
        session.send(missing)
        time.sleep(0.8)
        for line in session.log_text(offset).splitlines():
            match = re.match(r'^"([A-Za-z0-9_]+)" = "([^"]*)"(?: \( def\. "([^"]*)" \))?(.*)$', line.strip())
            if match:
                flags = match.group(4)
                found[match.group(1).lower()] = {"name": match.group(1), "value": match.group(2),
                                                 "default": match.group(3), "cheat": "cheat" in flags,
                                                 "replicated": "replicated" in flags, "source": "console"}
    return found


def t_convar(ctx, args):
    session = session_of(ctx, args)
    action = args.get("action", "get")
    with session.lock:
        if action == "get":
            names = args.get("names") or ([args["name"]] if args.get("name") else [])
            if not names:
                raise ToolError("get needs names")
            values = _convar_values(session, names)
            return {"convars": [values.get(name.lower(), {"name": name, "missing": True}) for name in names]}
        if action == "set":
            name, value = args.get("name"), args.get("value")
            if not name or value is None or not re.fullmatch(r"[A-Za-z0-9_]{1,64}", name):
                raise ToolError("set needs name and value")
            value = str(value).lower() if isinstance(value, bool) else str(value)
            if '"' in value or "\n" in value or ";" in value:
                raise ToolError("a value may not hold quotes, semicolons or line breaks")
            if name.lower() == "sv_cheats" and session.mode == "client":
                return {"ok": False, "refusal": "server_operator", "gate": "the server's operator",
                        "you_can_change_it": False, "why": "sv_cheats is the server's: only its operator changes it"}
            before = _convar_values(session, [name]).get(name.lower())
            if before is None:
                raise ToolError(f"no convar {name} in this game")
            offset = session.log_size()
            session.send([f'{name} "{value}"'])
            time.sleep(0.8)
            refusals = mcp_session.refusals_in(session.log_text(offset))
            _gate_hints(session, refusals)
            after = _convar_values(session, [name]).get(name.lower()) or {}
            ok = after.get("value") == value or (_number(after.get("value")) is not None and
                                                  _number(after.get("value")) == _number(value))
            if ok and name.lower() not in session.convars:
                session.convars[name.lower()] = before.get("value", "")
            answer = {"ok": ok, "name": name, "before": before.get("value"), "after": after.get("value"),
                      "refusals": refusals, "restored_at_quit": ok}
            if not ok and before.get("cheat") and not refusals:
                answer["hint"] = "a cheat variable: sv_cheats 1 is needed (gmod_convar get sv_cheats)"
            return answer
        if action == "restore":
            names = [name.lower() for name in (args.get("names") or list(session.convars))]
            commands = [f'{name} "{session.convars[name]}"' for name in names if name in session.convars]
            delivered = session.send(commands) if commands else []
            for name in names:
                session.convars.pop(name, None)
            return {"restored": commands, "delivered": delivered}
    raise ToolError("action is get, set or restore")


def _number(text):
    try:
        return float(text)
    except (TypeError, ValueError):
        return None


def t_remix(ctx, args):
    session = session_of(ctx, args)
    action = args.get("action", "overrides")
    key = args.get("key")
    if action in ("get", "set", "restore") and (not key or not re.fullmatch(r"rtx\.[A-Za-z0-9_.]+", key)):
        raise ToolError("key is an rtx.* option")
    if action == "get":
        return {"key": key, "rtx_conf": mcp_rtxdebug.call(session, "Remix.ConfigFile", [key]),
                "session": mcp_rtxdebug.call(session, "Remix.SessionConfig", [key])}
    if action == "set":
        restore = args.get("restore_value")
        if restore is None:
            conf = mcp_rtxdebug.call(session, "Remix.ConfigFile", [key])
            restore = conf.get("result") if conf.get("ok") and isinstance(conf.get("result"), str) else None
        if restore is None:
            raise ToolError("give restore_value: the value to put back (rtx.conf has none for this option)")
        return mcp_rtxdebug.call(session, "Remix.SetConfig", [key, str(args.get("value")), str(restore)])
    if action == "restore":
        return mcp_rtxdebug.call(session, "Remix.RestoreConfig", [key])
    if action == "debug_view":
        return mcp_rtxdebug.call(session, "Remix.SetDebugView", [clamp(args.get("index", 0), 0, 10000, 0),
                                                                 clamp(args.get("restore_index", 0), 0, 10000, 0)])
    if action == "overrides":
        return mcp_rtxdebug.call(session, "Remix.Overrides", [])
    if action == "vram":
        return mcp_rtxdebug.call(session, "Remix.Vram", [])
    if action == "restore_all":
        return mcp_rtxdebug.call(session, "RestoreAll", [])
    raise ToolError("action is get, set, restore, debug_view, overrides, vram or restore_all")


def chat_text(text) -> str:
    """Words for a console `say`: one line of at most 200 characters, without the quote or ';' that would end it."""
    text = " ".join(str(text or "").split())
    return text.replace('"', "'").replace(";", ",")[:200]


CHAT_INTERVAL = 0.7  # Source's say drops a player's line within TALK_INTERVAL (0.66 s in the SDK) of the last


def pace_chat(session) -> None:
    """Waits until a chat line of this session's player will not be dropped as too soon after its last one."""
    wait = getattr(session, "last_say", 0.0) + CHAT_INTERVAL - time.monotonic()
    if wait > 0:
        time.sleep(wait)
    session.last_say = time.monotonic()


PRESS = {"jump": "jump", "attack": "attack", "attack2": "attack2", "use": "use", "reload": "reload", "duck": "duck",
         "crouch": "duck", "speed": "speed", "run": "speed", "walk": "walk", "zoom": "zoom"}


def t_player(ctx, args):
    session = session_of(ctx, args)
    action = args["action"]
    if session.mode in HOST_MODES:
        payload = {key: value for key, value in args.items() if key != "session"}
        if action == "say":
            pace_chat(session)
        return bridge(session, "server", "Player", payload)
    if session.mode != "client":
        need_host(session, "the player")
    # On another player's server: what the player has there, the keys as console +/- commands and chat.
    if action == "say":
        text = chat_text(args.get("text"))
        if not text:
            raise ToolError("say needs text")
        with session.lock:
            pace_chat(session)
            delivered = session.send([f'say "{text}"'])
        return {"said": text, "delivered": delivered, "route": "console say"}
    if action == "move":
        keys = []
        forward, side = float(args.get("forward", 0) or 0), float(args.get("side", 0) or 0)
        keys += ["forward"] if forward > 0 else ["back"] if forward < 0 else []
        keys += ["moveright"] if side > 0 else ["moveleft"] if side < 0 else []
        keys += ["speed"] if args.get("run") else []
        keys += [PRESS[b] for b in args.get("buttons") or [] if b in PRESS]
        seconds = clamp(args.get("seconds", 1), 0.05, 30, 1.0)
    elif action == "press":
        keys = [PRESS[b] for b in args.get("buttons") or [] if b in PRESS]
        seconds = clamp(args.get("seconds", 0.2), 0.05, 30, 0.2)
    else:
        raise ToolError(f"'{action}' needs a game this copy hosts; on another server the player has their own keys "
                        "and chat (move, press, say): teleporting, looking at a point and giving items are server "
                        "or cheat commands there", {"mode": session.mode})
    if not keys:
        raise ToolError("nothing to press")
    with session.lock:
        session.send(["+" + key for key in keys])
        time.sleep(seconds)
        session.send(["-" + key for key in reversed(keys)])
    return {"pressed": keys, "seconds": seconds, "route": "console keys"}


def t_npc(ctx, args):
    session = session_of(ctx, args)
    need_host(session, "NPC control")
    action = args["action"]
    payload = {key: value for key, value in args.items() if key not in ("session", "action")}
    if action == "spawn":
        return bridge(session, "server", "NPCSpawn", payload)
    if action == "command":
        if not payload.get("npc") or not payload.get("command"):
            raise ToolError("command needs npc and command")
        payload["action"] = payload.pop("command")
        return bridge(session, "server", "NPC", payload)
    if action == "describe":
        return bridge(session, "server", "NPC", {"npc": payload.get("npc"), "action": "describe"})
    if action == "react":
        return bridge(session, "server", "React", payload)
    if action == "unreact":
        return bridge(session, "server", "Unreact", payload)
    if action == "rules":
        return bridge(session, "server", "Rules")
    if action == "list":
        return bridge(session, "server", "World", {"classes": ["^npc_"], "radius": payload.get("radius", 65536),
                                                    "limit": payload.get("limit", 100)})
    raise ToolError("action is spawn, command, describe, react, unreact, rules or list")


def t_spawn(ctx, args):
    session = session_of(ctx, args)
    need_host(session, "spawning")
    return bridge(session, "server", "Spawn", {key: value for key, value in args.items() if key != "session"})


def t_entity(ctx, args):
    session = session_of(ctx, args)
    need_host(session, "entity changes")
    return bridge(session, "server", "Entity", {key: value for key, value in args.items() if key != "session"})


def t_camera(ctx, args):
    session = session_of(ctx, args)
    need_host(session, "a held camera")
    if args.get("action", "hold") == "release":
        return bridge(session, "client", "ViewOff")
    return bridge(session, "client", "View", {key: args[key] for key in ("pos", "ang", "at", "fov", "hide_hud") if key in args})


# ---------------------------------------------------------------- building

LUA_PATH_RE = re.compile(r"^(?:[A-Za-z0-9_.\-]+/){0,6}[A-Za-z0-9_\-]+\.lua$")


def _live_path(session, path: str) -> Path:
    path = path.replace("\\", "/").lstrip("/")
    if not LUA_PATH_RE.fullmatch(path) or ".." in path.split("/"):
        raise ToolError("path is relative to the live add-on's lua folder and ends in .lua (autorun/server/x.lua, "
                        "gmod_mcp_live/x.lua)")
    return session.live / "lua" / path


def t_addon(ctx, args):
    session = session_of(ctx, args)
    if not getattr(session, "live_mounted", True):
        raise ToolError("live add-ons (addons/gmod_mcp_live) were not mounted before this game launched: use gmod_lua "
                        "for live scripts, or start the game with gmod_start")
    action = args.get("action", "list")
    lua_root = session.live / "lua"
    if action == "list":
        files = sorted(str(p.relative_to(lua_root)).replace("\\", "/") for p in lua_root.rglob("*.lua"))
        return {"addon": "garrysmod/addons/gmod_mcp_live", "files": files}
    path = _live_path(session, args.get("path", ""))
    relative = str(path.relative_to(lua_root)).replace("\\", "/")
    runs = session.__dict__.setdefault("addon_runs", {})   # path -> the realms it was run in this session
    if action == "write":
        content = args.get("content")
        if content is None:
            raise ToolError("write needs content")
        existed = path.exists()
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8", newline="\n")
        answer = {"written": relative, "bytes": len(content.encode("utf-8")), "replaced": existed}
        # GMod's own Lua refresh did not rerun a changed add-on file in the PoC's RTX starts (2026-12-16), so the
        # file runs again here in every realm it already ran in, and an autorun file in its realm(s) at once.
        realms = set(runs.get(relative, ()))
        if relative.startswith("autorun/server/"):
            realms.add("server")
        elif relative.startswith("autorun/client/"):
            realms.add("client")
        elif relative.startswith("autorun/"):
            realms |= {"server", "client"}
        if args.get("reload", True) and realms and session.mode in HOST_MODES:
            answer["reloaded"] = {realm: session.lua(realm, f'return include("{relative}")', timeout=30)
                                  for realm in sorted(realms)}
            for realm, result in answer["reloaded"].items():
                if result.get("ok"):
                    runs.setdefault(relative, set()).add(realm)
        answer["note"] = "autorun/ files also run at every map start of this session; run a new file with action run"
        return answer
    if action == "read":
        if not path.exists():
            raise ToolError(f"no file {relative}")
        return {"path": relative, "content": path.read_text(encoding="utf-8")}
    if action == "delete":
        path.unlink(missing_ok=True)
        return {"deleted": relative}
    if action == "run":
        if not path.exists():
            raise ToolError(f"no file {relative}")
        realm = args.get("realm", "server")
        answer = session.lua(realm, f'return include("{relative}")', timeout=30)
        if answer.get("ok"):
            runs.setdefault(relative, set()).add(realm)
        return answer
    raise ToolError("action is list, write, read, delete or run")


def t_module(ctx, args):
    session = session_of(ctx, args)
    action = args.get("action", "build")
    if action == "list":
        return {"modules": session.modules, "template": str(mcp_modules.TEMPLATE)}
    name = args.get("name") or ""
    if action == "build":
        ctx.progress("compiling")
        with session.lock:
            try:
                realm = args.get("realm") or ("client" if session.mode == "client" else "server")
                built = mcp_modules.build(session, name, realm, args.get("source"))
            except ValueError as error:
                raise ToolError(str(error)) from None
            if built.get("ok") and args.get("load", True):
                built["load"] = mcp_modules.load(session, name, built["build"])
            return built
    if action == "load":
        return mcp_modules.load(session, name, args.get("build"))
    raise ToolError("action is build, load or list")


# ---------------------------------------------------------------- the list

def tools() -> list[proto.Tool]:
    return [
        proto.Tool("gmod_copies", "List Garry's Mod installs this server knows (test copies plus 'field', the user's "
                   "own game which requires allow_field=true), what each holds (loader, RTX package, running PIDs) and "
                   "who holds the shared PoC lock.", S({}), t_copies, "Copies", read_only=True),
        proto.Tool("gmod_start", "Start a Garry's Mod install and wait until the map (or menu, or a joined server) is "
                   "up. Test copies start on a hidden desktop in single-player with -insecure and sv_cheats 1. Pass "
                   "copy='field' with allow_field=true (only when asked) to start the user's own game visibly with "
                   "Workshop, keeping their display settings and config.cfg. Takes the PoC lock.",
                   S({"copy": {"type": "string", "description": "A copy from gmod_copies (default poc; 'field' needs allow_field=true)."},
                      "root": {"type": "string", "description": "Or a Garry's Mod folder's absolute path."},
                      "allow_field": {"type": "boolean", "description": "Allow starting the user's own field game (only when asked in this conversation)."},
                      "map": {"type": ["string", "null"], "description": "Map to load (default gm_construct for test copies, null/menu for field)."},
                      "players": {"type": "integer", "minimum": 1, "maximum": 128, "description": "1 = single-player; more = a listen server this copy hosts."},
                      "connect": {"type": "string", "description": "host[:port] of a server to join instead of a map."},
                      "rtx": {"type": "boolean", "description": "RTX on through the loader (default); false starts vanilla (-nonativeloader)."},
                      "workshop": {"type": "boolean", "description": "Mount Workshop subscriptions (default false for test copies, true for field)."},
                      "insecure": {"type": "boolean", "description": "-insecure (default true for test copies unless connecting; false for field)."},
                      "cheats": {"type": "boolean", "description": "sv_cheats at start (default 1 in test single-player; unset for field)."},
                      "lan": {"type": "boolean", "description": "sv_lan 1 for a listen server (default)."},
                      "port": {"type": "integer", "minimum": 1024, "maximum": 65535},
                      "visible": {"type": "boolean", "description": "Show the window on the screen (default false for test copies, true for field)."},
                      "width": {"type": "integer"}, "height": {"type": "integer"},
                      "idle_minutes": {"type": "number", "description": "Quit after this long idle (default 30 for test copies, 0/disabled for field)."},
                      "extra": {"type": "array", "items": {"type": "string"}, "description": "More launch arguments."},
                      "wait_seconds": {"type": "number", "description": "How long this call waits for the map (default 300)."},
                      "lock_wait_seconds": {"type": "number", "description": "How long to wait for the PoC lock (default 60)."}}),
                   t_start, "Start a game", open_world=False),
        proto.Tool("gmod_attach", "Attach to an already-running Garry's Mod game (a Steam-launched field game with "
                   "allow_field=true, or a running test copy) without restarting it. Reads console.log only from attach "
                   "time (add -condebug in Steam for console reading; screenshots, Lua, world, player and NPC tools work "
                   "even without it). Use gmod_detach when done so the game stays open.",
                   S({"copy": {"type": "string", "description": "A copy from gmod_copies (e.g. 'field'); omitted auto-picks a single running copy."},
                      "root": {"type": "string", "description": "Or a Garry's Mod folder's absolute path."},
                      "allow_field": {"type": "boolean", "description": "Allow attaching to the user's own field game (only when asked in this conversation)."},
                      "pid": {"type": "integer", "description": "Main game PID when several games of the same folder run (-multirun)."},
                      "mode": {"type": "string", "enum": ["auto", "singleplayer", "listen_host", "client", "menu"], "description": "Game mode (default auto-detected via bridge)."},
                      "lock_wait_seconds": {"type": "number", "description": "How long to wait for the PoC lock (default 60)."}}),
                   t_attach, "Attach to running game", open_world=False),
        proto.Tool("gmod_detach", "Disconnect from a session without closing the game: unloads the Lua bridges "
                   "(restoring HUD/camera/hooks), restores convars changed by this session, removes temporary MCP files "
                   "and releases the PoC lock when idle.",
                   S({"session": SESSION, "restore": {"type": "boolean", "description": "Restore convars changed by this session (default true)."}}),
                   t_detach, "Detach"),
        proto.Tool("gmod_wait", "Wait for a session's map to load (after gmod_start or gmod_map timed out), the menu, a "
                   "quiet console, a console line (regular expression) or the game's exit.",
                   S({"session": SESSION, "until": {"type": "string", "enum": ["map", "menu", "quiet", "console", "exit"]},
                      "pattern": {"type": "string"}, "seconds": {"type": "number"}, "quiet_seconds": {"type": "number"}}),
                   t_wait, "Wait", read_only=True),
        proto.Tool("gmod_status", "A session's state: copy, map, mode (singleplayer, listen_host, client, menu), the "
                   "host's view of the game, and the gates: which routes (server Lua, client Lua, menu Lua, RTXDebug's "
                   "developer gate, sv_cheats) are open and why.",
                   S({"session": SESSION, "gates": {"type": "boolean"}}), t_status, "Status", read_only=True),
        proto.Tool("gmod_quit", "Quit a launched game: undo changed convars, restore Steam Cloud settings (test copies "
                   "only; field config.cfg is kept), send console quit, clean temporary files and release the PoC lock. "
                   "On an attached session, detaches without closing the externally started game.",
                   S({"session": SESSION, "restore": {"type": "boolean"}}), t_quit, "Quit", destructive=True),
        proto.Tool("gmod_map", "Change the map (a game this copy hosts), join a server (connect host:port) or "
                   "disconnect to the menu, and wait for it.",
                   S({"session": SESSION, "map": {"type": "string"}, "connect": {"type": "string"},
                      "disconnect": {"type": "boolean"}, "wait_seconds": {"type": "number"}}), t_map, "Change map"),
        proto.Tool("gmod_screenshot", "See the game: the game's own capture of the presented (path-traced) frame, "
                   "returned as an image. Hides the HUD and view model by default; camera holds a view for the shot.",
                   S({"session": SESSION, "hide_hud": {"type": "boolean"},
                      "camera": {"type": "object", "properties": {"pos": VEC, "ang": VEC, "at": VEC, "fov": {"type": "number"}}},
                      "method": {"type": "string", "enum": ["auto", "jpeg", "window"]},
                      "quality": {"type": "integer"}, "max_width": {"type": "integer"},
                      "settle_seconds": {"type": "number"}}), t_screenshot, "Screenshot", read_only=True),
        proto.Tool("gmod_console_read", "Read this session's own console output (never an older log). In "
                   "multiplayer only engine lines about this session's commands and tool markers are returned: the "
                   "console there holds other players' chat and ids.",
                   S({"session": SESSION, "since": {"type": ["string", "integer"], "description": "'last' (default), 'start' or a byte offset."},
                      "grep": {"type": "string"}, "max_lines": {"type": "integer"}}),
                   t_console_read, "Read console", read_only=True),
        proto.Tool("gmod_world", "The local player (position, view, health, weapons, what they look at) and the "
                   "nearest entities with NPC state, from the server bridge. Players are never named.",
                   S({"session": SESSION, "radius": {"type": "number"}, "limit": {"type": "integer"},
                      "classes": {"type": "array", "items": {"type": "string"}, "description": "Lua patterns, e.g. ^npc_."},
                      "center": VEC}), t_world, "World", read_only=True),
        proto.Tool("gmod_events", "Game events since a sequence number: damage, deaths, use, spawns, NPC arrivals, "
                   "reaction rules firing, the local player's chat in single-player (nobody's in multiplayer). Pass "
                   "the answer's next as since to poll.",
                   S({"session": SESSION, "since": {"type": "integer"}, "limit": {"type": "integer"},
                      "types": {"type": "array", "items": {"type": "string"}}}), t_events, "Events", read_only=True),
        proto.Tool("gmod_rtxdebug", "Call any RTXDebug function (Status, Engine.Entities, Interfaces.Materials, "
                   "Remix.Vram, Lua.Hooks, Memory.Read, ...: the debug module's README). Its own gates decide; a "
                   "refusal names the gate.",
                   S({"session": SESSION, "method": {"type": "string"}, "args": {"type": "array"},
                      "timeout": {"type": "number"}}, ["method"]), t_rtxdebug, "RTXDebug"),
        proto.Tool("gmod_probe", "rtx_agent's measurements in an RTX game: health (components, VRAM, hooks), frames "
                   "(fps, p99, hitches over N seconds), profile (Lua hook cost), exercise (spawn/undo rounds).",
                   S({"session": SESSION, "probe": {"type": "string", "enum": ["health", "frames", "profile", "exercise"]},
                      "seconds": {"type": "number"}, "rounds": {"type": "integer"}}, ["probe"]), t_probe, "Measure"),
        proto.Tool("gmod_console", "Send console commands as the player types them. Answers with the engine's "
                   "refusals (unknown command, needs sv_cheats 1, only the server's operator) and whether the "
                   "player could open that gate. The server drops a chat line sent too soon (about 0.7 s) after the "
                   "player's last; gmod_player say waits for that.",
                   S({"session": SESSION, "commands": {"type": "array", "items": {"type": "string"}, "minItems": 1, "maxItems": 50},
                      "wait_seconds": {"type": "number"}}, ["commands"]), t_console, "Console"),
        proto.Tool("gmod_lua", "Run Lua and get its return values as JSON. server realm: a game this copy hosts "
                   "(lua_run); client realm: the host's client (SendLua) or, on another server, lua_run_cl where "
                   "sv_allowcslua 1; menu realm: RTXDebug's developer gate only. Vectors, angles and entities come "
                   "back as plain data.",
                   S({"session": SESSION, "realm": {"type": "string", "enum": ["server", "client", "menu"]},
                      "code": {"type": "string"}, "timeout": {"type": "number"}}, ["code"]), t_lua, "Run Lua"),
        proto.Tool("gmod_convar", "Get, set or restore console variables. Changes are recorded and put back at quit; "
                   "a refused change says whether sv_cheats or the server's operator stands in the way.",
                   S({"session": SESSION, "action": {"type": "string", "enum": ["get", "set", "restore"]},
                      "name": {"type": "string"}, "names": {"type": "array", "items": {"type": "string"}},
                      "value": {"type": ["string", "number", "boolean"]}}), t_convar, "Convars"),
        proto.Tool("gmod_remix", "RTX Remix options through RTXDebug: get (rtx.conf and this session's value), set "
                   "(with the value to restore), restore, debug_view (index), overrides, vram, restore_all. Options "
                   "outside RemixConfig's list need the developer gate.",
                   S({"session": SESSION, "action": {"type": "string", "enum": ["get", "set", "restore", "debug_view", "overrides", "vram", "restore_all"]},
                      "key": {"type": "string"}, "value": {"type": ["string", "number", "boolean"]},
                      "restore_value": {"type": ["string", "number", "boolean"]}, "index": {"type": "integer"},
                      "restore_index": {"type": "integer"}}), t_remix, "Remix options"),
        proto.Tool("gmod_player", "Play as the local player. In a game this copy hosts: teleport, look (ang or at), "
                   "move (forward/side -1..1, seconds, run, buttons), goto (walks there, reports arrival or being "
                   "stuck as a drive_done event), press (buttons: jump, attack, attack2, use, reload, duck, speed, "
                   "walk, zoom), track (keep looking at a target), stop, give, weapon, strip, ammo, god, noclip, "
                   "health, kill, respawn, say. On another server: move and press as the player's keys, and say.",
                   S({"session": SESSION, "action": {"type": "string", "enum": ["teleport", "look", "move", "goto", "press", "track", "stop", "give", "weapon", "strip", "ammo", "god", "noclip", "health", "kill", "respawn", "say"]},
                      "pos": {"type": ["array", "string", "integer"]}, "ang": VEC, "at": {"type": ["array", "string", "integer"]},
                      "target": {"type": ["array", "string", "integer"]}, "look_at": {"type": ["array", "string", "integer"]},
                      "forward": {"type": "number"}, "side": {"type": "number"}, "seconds": {"type": "number"},
                      "run": {"type": "boolean"}, "radius": {"type": "number"}, "timeout": {"type": "number"},
                      "buttons": {"type": "array", "items": {"type": "string"}}, "class": {"type": "string"},
                      "select": {"type": "boolean"}, "type": {"type": "string"}, "amount": {"type": "integer"},
                      "on": {"type": "boolean"}, "health": {"type": "number"}, "armor": {"type": "number"},
                      "text": {"type": "string"}}, ["action"]), t_player, "Player"),
        proto.Tool("gmod_npc", "NPCs that react to the player. spawn (class, pos or in front, weapon, model, name, "
                   "health, disposition to the player); command an npc (goto, follow, unfollow, face, attack, flee, "
                   "relationship, gesture, sequence, say: chat line and a speech bubble, sound, stop, health, weapon, "
                   "remove); react: a rule the game runs by itself (trigger near, far, sees, damaged, used, chat, "
                   "killed; actions run in order with delays); unreact, rules, list, describe. An npc is an index, a "
                   "name or 'look'.",
                   S({"session": SESSION, "action": {"type": "string", "enum": ["spawn", "command", "describe", "react", "unreact", "rules", "list"]},
                      "npc": {"type": ["string", "integer"]}, "class": {"type": "string"}, "pos": {"type": ["array", "string", "integer"]},
                      "distance": {"type": "number"}, "yaw": {"type": "number"}, "weapon": {"type": "string"},
                      "model": {"type": "string"}, "name": {"type": "string"}, "health": {"type": "number"},
                      "disposition": {"type": "string", "enum": ["hate", "fear", "like", "neutral"]},
                      "squad": {"type": "string"}, "keyvalues": {"type": "object"},
                      "command": {"type": "string", "enum": ["goto", "follow", "unfollow", "face", "attack", "flee", "relationship", "gesture", "sequence", "say", "sound", "stop", "health", "weapon", "remove"]},
                      "target": {"type": ["array", "string", "integer"]}, "run": {"type": "boolean"},
                      "text": {"type": "string"}, "seconds": {"type": "number"}, "priority": {"type": "integer"},
                      "value": {"type": "number"}, "path": {"type": "string"}, "sound": {"type": "string"},
                      "arrive": {"type": "number"},
                      "trigger": {"type": "string", "enum": ["near", "far", "sees", "damaged", "used", "chat", "killed"]},
                      "radius": {"type": "number"}, "cooldown": {"type": "number"}, "once": {"type": "boolean"},
                      "words": {"type": "array", "items": {"type": "string"}},
                      "actions": {"type": "array", "items": {"type": "object"}, "description": "Each {\"do\": <command>, ...its fields, \"delay\": seconds}."},
                      "rule": {"type": "integer"}, "limit": {"type": "integer"}}, ["action"]), t_npc, "NPCs"),
        proto.Tool("gmod_spawn", "Spawn a prop (model), ragdoll (model), entity or weapon (class) or vehicle (a "
                   "spawn-list name such as Jeep) in front of the player or at pos, optionally frozen. The player's "
                   "undo list gets it.",
                   S({"session": SESSION, "kind": {"type": "string", "enum": ["prop", "ragdoll", "entity", "weapon", "vehicle"]},
                      "model": {"type": "string"}, "class": {"type": "string"}, "pos": VEC, "ang": VEC,
                      "distance": {"type": "number"}, "lift": {"type": "number"}, "frozen": {"type": "boolean"},
                      "name": {"type": "string"}, "keyvalues": {"type": "object"}}, ["kind"]), t_spawn, "Spawn"),
        proto.Tool("gmod_entity", "Change or remove an entity (index, name or 'look'): pos, ang, freeze, velocity, "
                   "color [r,g,b,a], material, model, health, name, ignite seconds, extinguish, keyvalues, an input "
                   "with param and delay.",
                   S({"session": SESSION, "target": {"type": ["string", "integer"]}, "pos": VEC, "ang": VEC,
                      "freeze": {"type": "boolean"}, "velocity": VEC, "color": {"type": "array", "items": {"type": "number"}},
                      "material": {"type": "string"}, "model": {"type": "string"}, "health": {"type": "number"},
                      "name": {"type": "string"}, "ignite": {"type": "number"}, "extinguish": {"type": "boolean"},
                      "keyvalues": {"type": "object"}, "input": {"type": "string"}, "param": {"type": ["string", "number"]},
                      "delay": {"type": "number"}, "remove": {"type": "boolean"}}, ["target"]), t_entity, "Entity"),
        proto.Tool("gmod_camera", "Hold a camera (pos with ang or at, fov) with the HUD hidden, or release it.",
                   S({"session": SESSION, "action": {"type": "string", "enum": ["hold", "release"]}, "pos": VEC,
                      "ang": VEC, "at": VEC, "fov": {"type": "number"}, "hide_hud": {"type": "boolean"}}),
                   t_camera, "Camera"),
        proto.Tool("gmod_addon", "A Lua add-on written while the game runs (garrysmod/addons/gmod_mcp_live of the "
                   "copy, made at start, removed at quit and kept in the evidence): write, read, list, delete, run "
                   "(include in a realm). A write runs the file again in every realm it already ran in, and an "
                   "autorun/ file in its realm at once (reload false to only write); autorun/ files also run at each "
                   "map start.",
                   S({"session": SESSION, "action": {"type": "string", "enum": ["list", "write", "read", "delete", "run"]},
                      "path": {"type": "string", "description": "Under lua/, e.g. autorun/server/greeter.lua."},
                      "content": {"type": "string"}, "realm": {"type": "string", "enum": ["server", "client"]},
                      "reload": {"type": "boolean"}}),
                   t_addon, "Live add-on"),
        proto.Tool("gmod_module", "A binary module built while the game runs: build compiles C++ (source, or the "
                   "template with Build, Hello and Sum) with MSVC against the GMod Lua headers into "
                   "gmcl_/gmsv_<name>_b<n>_win64.dll, copies it to lua/bin and require()s it (load true); every "
                   "build has a new name and fills the global table <name>. On another server: a client module, "
                   "loaded where that server allows client Lua (sv_allowcslua 1).",
                   S({"session": SESSION, "action": {"type": "string", "enum": ["build", "load", "list"]},
                      "name": {"type": "string"}, "realm": {"type": "string", "enum": ["server", "client"]},
                      "source": {"type": "string"}, "load": {"type": "boolean"}, "build": {"type": "integer"}}),
                   t_module, "Binary module"),
    ]


def run(tool: proto.Tool, ctx, arguments: dict) -> dict:
    """A tools/call: validated arguments, the handler, and its answer or refusal as a tool result."""
    problems = proto.validate(tool.schema, arguments)
    if problems:
        return proto.tool_result([proto.text("invalid arguments: " + "; ".join(problems))], is_error=True)
    try:
        value = tool.handler(ctx, arguments)
    except ToolError as error:
        body = {"error": str(error)}
        body.update(error.data)
        return proto.tool_result([proto.text(_cap(proto.as_text(body)))], is_error=True)
    if isinstance(value, dict) and "content" in value and "isError" in value:
        return value
    return proto.tool_result([proto.text(_cap(proto.as_text(value)))])


def _cap(text: str) -> str:
    if len(text) <= TEXT_LIMIT:
        return text
    return text[:TEXT_LIMIT] + f"\n... (cut: {len(text) - TEXT_LIMIT} more characters; narrow the request)"
