"""Runs or attaches to one Garry's Mod game for the GMod MCP server, on the desktop this process was started on.

For test copies, the server starts it through tools/lib/hidden_desktop.py so the host and its game stay on a desktop
that is never shown; for visible field starts and attached games, it runs directly on the user's desktop. Window
lookups, console text through WM_COPYDATA and PrintWindow captures work in both modes. The server talks to it with
JSON lines on stdin and stdout ({"id", "op", "args"} -> {"id", "ok", "result" | "error"}; events {"event": ...}).
For launched test copies, stdin EOF or idle time quits the game cleanly (with settings_back for Steam Cloud). For
attached games and visible field games, detach (and stdin EOF when detach_on_eof is set) restores convars and leaves
the user's game running. See mcp_host.py.md.

usage: python -I -B tools/gmod_mcp/mcp_host.py --config <host-config.json>
"""
from __future__ import annotations

import ctypes
import hashlib
import json
import os
import queue
import shutil
import subprocess
import sys
import threading
import time
import traceback
from pathlib import Path

HERE = Path(__file__).resolve().parent
TOOLS = HERE.parent
for entry in (str(HERE), str(TOOLS)):
    if entry not in sys.path:
        sys.path.insert(0, entry)
import mcp_copies  # noqa: E402
import poc_session as ps  # noqa: E402

PROTOCOL = 1
MONITOR_INTERVAL = 2.0
_CHANNEL = None
_WRITE = threading.Lock()


def emit(message: dict) -> None:
    """One protocol line to the server; nothing else may write to the real stdout."""
    data = (json.dumps(message, default=str, ensure_ascii=True) + "\n").encode("utf-8")
    with _WRITE:
        try:
            _CHANNEL.write(data)
            _CHANNEL.flush()
        except (OSError, ValueError, AttributeError):
            pass


def log(text: str) -> None:
    try:
        sys.stderr.write(f"{ps.now()} {text}\n")
        sys.stderr.flush()
    except (OSError, ValueError):
        pass


def print_window(hwnd: int, timeout: float = ps.SCREENSHOT_TIMEOUT):
    """The game window's client area through PrintWindow (PW_RENDERFULLCONTENT), with no screen-grab fallback: on
    a hidden desktop a screen grab would show the person's own screen. Returns (image, details); details say
    `black` when the picture is empty (a game without RTX on a hidden desktop)."""
    from PIL import Image, ImageStat  # Pillow, only for this capture

    if ps.window_hung(hwnd):
        raise ps.Failure("cannot capture a hung game window")
    done, out, errors = threading.Event(), [], []

    def capture():
        try:
            rect = ps.wintypes.RECT()
            ps.user32.GetClientRect(hwnd, ctypes.byref(rect))
            width, height = rect.right - rect.left, rect.bottom - rect.top
            if width <= 0 or height <= 0:
                raise ps.Failure("the game window has no client area")
            window_dc = ps.user32.GetDC(hwnd)
            memory_dc = ps.gdi32.CreateCompatibleDC(window_dc)
            bitmap = ps.gdi32.CreateCompatibleBitmap(window_dc, width, height)
            previous = ps.gdi32.SelectObject(memory_dc, bitmap)
            try:
                ps.user32.PrintWindow(hwnd, memory_dc, 0x1 | 0x2)
                header = ps.BITMAPINFOHEADER(ctypes.sizeof(ps.BITMAPINFOHEADER), width, -height, 1, 32, 0, 0, 0, 0, 0, 0)
                pixels = ctypes.create_string_buffer(width * height * 4)
                ps.gdi32.GetDIBits(memory_dc, bitmap, 0, height, pixels, ctypes.byref(header), 0)
                picture = Image.frombuffer("RGB", (width, height), pixels.raw, "raw", "BGRX", 0, 1)
            finally:
                ps.gdi32.SelectObject(memory_dc, previous)
                ps.gdi32.DeleteObject(bitmap)
                ps.gdi32.DeleteDC(memory_dc)
                ps.user32.ReleaseDC(hwnd, window_dc)
            stat = ImageStat.Stat(picture)
            black = max(stat.extrema[channel][1] for channel in range(3)) < 8
            out.append((picture, {"width": width, "height": height, "method": "PrintWindow", "black": black,
                                  "mean_rgb": [round(value, 1) for value in stat.mean]}))
        except Exception as error:  # noqa: BLE001 (reported to the caller)
            errors.append(error)
        finally:
            done.set()

    threading.Thread(target=capture, name="print-window", daemon=True).start()
    if not done.wait(timeout):
        raise ps.Failure(f"window capture timed out after {timeout:g} s")
    if errors:
        raise ps.Failure(f"window capture failed: {errors[0]}")
    return out[0]


class Host:
    def __init__(self, config: dict):
        self.config = config
        self.root = Path(config["root"])
        self.evidence = Path(config["evidence"])
        self.evidence.mkdir(parents=True, exist_ok=True)
        self.arguments = [str(part) for part in config.get("arguments") or []]
        self.attach_pid: int | None = int(config["attach_pid"]) if config.get("attach_pid") else None
        self.attached = self.attach_pid is not None
        self.field = bool(config.get("field", False))
        self.detach_on_eof = bool(config.get("detach_on_eof", self.attached))
        self.watch_health = bool(config.get("watch_health", not self.attached))
        self.hang_grace = float(config.get("hang_grace", ps.HANG_GRACE))
        self.idle_seconds = float(config.get("idle_seconds", 0 if self.attached else 1800))
        self.quit_timeout = float(config.get("quit_timeout", 90))
        self.settings_back_enabled = bool(config.get("settings_back", not (self.attached or self.field)))
        self.record: dict = {"root": str(self.root), "arguments": self.arguments, "started": ps.now(),
                             "attached": self.attached, "field": self.field,
                             "desktop": os.environ.get("NL_HIDDEN_DESKTOP") or "visible"}
        self.lock = threading.RLock()           # window operations and health checks, one at a time
        self.finishing = threading.Lock()
        self.finish_once = threading.Lock()
        self.activity = time.monotonic()
        self.process = None
        self.health = None
        self.watchdog = None
        self.remix_log = self.root / "rtx-remix" / "logs" / "remix-dxvk.log"
        self.remix_mtime = None
        self.settings = None
        self.quitting = False
        self.ended = threading.Event()

    def _pid(self) -> int | None:
        if self.attached:
            return self.attach_pid
        return self.process.pid if self.process is not None else None

    def _alive(self) -> bool:
        if self.attached:
            return bool(self.attach_pid and mcp_copies.pid_alive(self.attach_pid))
        return self.process is not None and self.process.poll() is None

    def _backup_config(self) -> None:
        """Read-only backup of the install's config.cfg before a field session touches anything (AGENTS.md rule 1)."""
        cfg = self.root / "garrysmod" / "cfg" / "config.cfg"
        if cfg.is_file():
            try:
                shutil.copy2(cfg, self.evidence / "config-before.cfg")
                self.record["config_backup"] = "config-before.cfg"
            except OSError as error:
                self.record["config_backup_error"] = str(error)

    # ------------------------------------------------------------ launch, attach and end

    def attach(self) -> dict:
        pid = self.attach_pid
        if not pid or not mcp_copies.pid_alive(pid):
            raise ps.Failure(f"process {pid} is not running")
        if not ps.console_window(pid):
            raise ps.Failure(f"process {pid} has no Valve001 window")
        if self.field:
            self._backup_config()
        executable = ps.game_executable(self.root)
        self.record["executable"] = str(executable.relative_to(self.root)).replace("\\", "/") if executable.is_file() else executable.name
        self.record["pid"] = pid
        self.remix_mtime = self.remix_log.stat().st_mtime_ns if self.remix_log.exists() else None
        threading.Thread(target=self.monitor, name="host-monitor", daemon=True).start()
        log(f"attached to {self.record['executable']} pid {pid}")
        return {"pid": pid, "executable": self.record["executable"], "desktop": self.record["desktop"], "attached": True}

    def launch(self) -> dict:
        root = self.root
        if ps.game_processes(root):
            raise ps.Failure("a game from this copy is already running")
        if self.field:
            self._backup_config()
        else:
            console_log = root / "garrysmod" / "console.log"
            if console_log.exists():
                shutil.move(str(console_log), str(self.evidence / "console-before.log"))
        self.remix_log = root / "rtx-remix" / "logs" / "remix-dxvk.log"
        self.remix_mtime = self.remix_log.stat().st_mtime_ns if self.remix_log.exists() else None
        remix_before = ps.read_shared(self.remix_log)
        if not self.field and ps.ensure_app_id(root):
            self.record["app_id_file"] = "written"
        self.settings = ps.field_settings() if self.settings_back_enabled else None
        self.record["settings_source"] = hashlib.sha256(self.settings).hexdigest() if self.settings else None
        waiting = ps.keep_crash_reports(root, self.evidence / "crash-reports-before")
        if waiting:
            self.record["crash_reports_before"] = waiting
        environment = dict(os.environ)
        for name in ("NATIVE_LOADER_DISABLE", "RTX_AUTOMATION_DISABLE_BLOCKING_DIALOG_BOXES", "NL_TESTS_VISIBLE_DESKTOP"):
            environment.pop(name, None)  # the last would grant Remix's crash-upload consent (poc_session.py.md)
        if self.field:
            # Pass Steam's app id in the environment instead of writing steam_appid.txt into the Steam-managed install.
            environment["SteamAppId"] = "4000"
            environment["SteamGameId"] = "4000"
        environment["NATIVE_LOADER_EXIT_REPORT"] = "quiet"
        self.launched_at = ps.filetime_now()
        executable = ps.game_executable(root)
        self.record["executable"] = str(executable.relative_to(root)).replace("\\", "/")
        self.process = subprocess.Popen([str(executable), *self.arguments], cwd=str(root), env=environment,
                                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.record["pid"] = self.process.pid
        if self.watch_health:
            self.health = ps.RunHealth(self.process, self.remix_log, remix_before, self.record, self.hang_grace)
            self.watchdog = ps.CrashPromptWatchdog(self.process, root, self.evidence, end_game=self.stop)
            self.watchdog.start()
        threading.Thread(target=self.monitor, name="host-monitor", daemon=True).start()
        log(f"launched {self.record['executable']} pid {self.process.pid}")
        return {"pid": self.process.pid, "executable": self.record["executable"], "desktop": self.record["desktop"]}

    def stop(self) -> list[int]:
        if self.attached or self.process is None:
            return []
        stopped, others = ps.stop_ours(self.process, self.root, self.launched_at)
        if others:
            self.record["not_ours"] = sorted(set(self.record.get("not_ours", [])) | set(others))
        return stopped

    def monitor(self) -> None:
        while not self.ended.is_set():
            time.sleep(MONITOR_INTERVAL)
            if self.quitting or self.ended.is_set():
                continue
            if not self._alive():
                if self.attached:
                    self.record.setdefault("quit", "the attached game exited")
                    self.record["normal_quit"] = True
                else:
                    self.record.setdefault("quit", "the game exited by itself")
                    self.record["normal_quit"] = False
                self.finish()
                return
            if self.watch_health and self.health is not None:
                if not self.lock.acquire(timeout=0.5):
                    continue  # an operation runs and checks health itself
                try:
                    self.health.check()
                except ps.Failure as error:
                    self.lock.release()
                    self.fail(str(error))
                    return
                except Exception as error:  # noqa: BLE001
                    self.record.setdefault("monitor_errors", []).append(str(error))
                else:
                    self.lock.release()
            if not self.attached and self.idle_seconds > 0 and time.monotonic() - self.activity > self.idle_seconds:
                log(f"idle for {self.idle_seconds:.0f} s: quitting")
                self.quit({"reason": f"idle for {self.idle_seconds:.0f} s (no request from the server)"})
                return

    def fail(self, reason: str) -> None:
        """The game failed (device lost, hung past the grace): no more console text; give Remix its exit grace,
        then end the game and its helpers, as poc_session does."""
        if self.attached:
            return
        with self.finishing:
            if self.quitting:
                return
            self.quitting = True
        log(f"failed: {reason}")
        self.record["failed"], self.record["normal_quit"] = reason, False
        self.record["quit"] = "skipped after failure"
        since = time.monotonic()
        if not ps.wait_exit(self.process, ps.FAILURE_EXIT_TIMEOUT):
            self.record["terminated_processes"] = self.stop()
            ps.wait_exit(self.process, 5)
        self.record["failure_exit_wait_seconds"] = round(time.monotonic() - since, 1)
        self.finish()

    def op_detach(self, args: dict) -> dict:
        """Disconnect without closing the game: run convar-restore commands if given, then end this host."""
        with self.finishing:
            if self.quitting:
                self.ended.wait(30)
                return self.record
            self.quitting = True
        self.record["quit_reason"] = args.get("reason") or "detached"
        self.record["detached"] = True
        try:
            with self.lock:
                pid = self._pid()
                if pid and self._alive():
                    hwnd = ps.console_window(pid)
                    before = []
                    for command in args.get("commands_before") or []:
                        before.append({"command": command, "sent": bool(hwnd) and self.send_one(hwnd, command)})
                    if before:
                        self.record["commands_before_detach"] = before
                self.record["game_left_running"] = self._alive()
                self.record["normal_quit"] = True
        except Exception as error:  # noqa: BLE001
            self.record["detach_error"] = str(error)
        self.finish()
        return self.record

    def quit(self, args: dict) -> dict:
        if self.attached and not args.get("force_quit_game"):
            return self.op_detach(args)
        with self.finishing:
            if self.quitting:
                self.ended.wait(self.quit_timeout + 120)
                return self.record
            self.quitting = True
        self.record["quit_reason"] = args.get("reason") or "requested"
        try:
            with self.lock:
                if self.process is not None and self.process.poll() is None:
                    hwnd = ps.console_window(self.process.pid)
                    before = []
                    for command in args.get("commands_before") or []:
                        before.append({"command": command, "sent": bool(hwnd) and self.send_one(hwnd, command)})
                    if before:
                        self.record["commands_before_quit"] = before
                    if hwnd and self.settings is not None and args.get("settings_back", True):
                        sleep = self.health.sleep if self.health is not None else time.sleep
                        self.record["settings_back"] = ps.settings_back(
                            self.root, self.settings, lambda command: self.send_one(hwnd, command), sleep)
                    self.record["quit"] = "console" if hwnd and self.send_one(hwnd, "quit") else "console unavailable"
                    check = self.health.check if (self.watch_health and self.health is not None) else None
                    if ps.wait_exit(self.process, self.quit_timeout, check):
                        self.record["normal_quit"] = self.record["quit"] == "console" and self.process.returncode == 0
                    else:
                        self.record["terminated_processes"] = self.stop()
                        ps.wait_exit(self.process, 5)
                        self.record["normal_quit"] = False
                else:
                    self.record.setdefault("quit", "the game had exited")
                    self.record["normal_quit"] = False
        except ps.Failure as error:
            self.record["failed"], self.record["normal_quit"] = str(error), False
            if self.process is not None and not ps.wait_exit(self.process, ps.FAILURE_EXIT_TIMEOUT):
                self.record["terminated_processes"] = self.stop()
                ps.wait_exit(self.process, 5)
        self.finish()
        return self.record

    def finish(self) -> None:
        """The common end: helpers, watchdog, the exit's meaning, crash reports and logs; once, whichever thread
        (an operation's quit, the monitor's idle quit or failure, the game's own exit) gets here first."""
        with self.finish_once:
            if self.ended.is_set():
                return
            with self.finishing:
                self.quitting = True
            self._finish()

    def _finish(self) -> None:
        try:
            detached = bool(self.record.get("detached"))
            if detached or self.attached:
                if self.watchdog is not None:
                    self.watchdog.close()
                ps.copy_if_present(self.root / "native-loader" / "logs" / "loader.log", self.evidence / "loader.log")
                ps.copy_if_present(self.root / "garrysmod" / "data" / "native-loader" / "status.json", self.evidence / "status.json")
            else:
                try:
                    time.sleep(2)
                    leftovers = self.stop()
                    if leftovers:
                        self.record["terminated_helpers"] = leftovers
                finally:
                    if self.watchdog is not None:
                        self.watchdog.close()
                self.record["exit"] = self.process.poll() if self.process is not None else None
                if self.record["exit"] is None:
                    self.record["failed"], self.record["normal_quit"] = "game did not exit after bounded shutdown", False
                if self.watch_health and self.health is not None:
                    try:
                        self.health.check()
                    except ps.Failure as error:
                        self.record.setdefault("failed", str(error))
                        self.record["normal_quit"] = False
                ps.describe_exit(self.record)
                if self.watchdog is not None and self.watchdog.error_window:
                    self.record["error_window"] = self.watchdog.error_window
                    self.record.setdefault("failed", f'the game stopped at an error window ("{self.watchdog.error_window}")')
                    self.record["normal_quit"] = False
                if self.watchdog is not None and self.watchdog.answered:
                    self.record["declined_crash_prompts"] = self.watchdog.answered
                if not self.record.get("normal_quit"):
                    errors: list[str] = []
                    reports = self.watchdog.reports if self.watchdog is not None else set()
                    crashed = sorted(reports | set(ps.keep_crash_reports(self.root, self.evidence / "crash-reports", errors)))
                    if crashed:
                        self.record["crash_reports"] = crashed
                if not self.field:
                    text = ps.read_shared(self.root / "garrysmod" / "console.log")
                    (self.evidence / "console.log").write_text(text, encoding="utf-8", newline="")
                ps.copy_if_present(self.root / "native-loader" / "logs" / "loader.log", self.evidence / "loader.log")
                ps.copy_if_present(self.root / "garrysmod" / "data" / "native-loader" / "status.json", self.evidence / "status.json")
                if self.remix_log.exists() and self.remix_log.stat().st_mtime_ns != self.remix_mtime:
                    ps.copy_if_present(self.remix_log, self.evidence / "remix-dxvk.log")
                    self.record["remix_log"] = True
        except Exception as error:  # noqa: BLE001 (the end must be reported whatever happens)
            self.record.setdefault("finish_errors", []).append(f"{error}\n{traceback.format_exc()}")
        self.record["finished"] = ps.now()
        ps.write_json(self.evidence / "record.json", self.record)
        self.ended.set()
        emit({"event": "ended", "record": self.record})

    # ------------------------------------------------------------ operations

    def send_one(self, hwnd: int, command: str, attempts: int = 6) -> bool:
        if self.watch_health and self.health is not None:
            self.health.before_window(hwnd)
            return ps.console(hwnd, command, attempts=attempts, check=self.health.before_window)
        return ps.console(hwnd, command, attempts=attempts)

    def op_state(self, args: dict) -> dict:
        running = self._alive()
        pid = self._pid()
        state = {"running": running, "pid": pid, "attached": self.attached, "field": self.field,
                 "exit": None if self.attached or self.process is None else self.process.poll(),
                 "failed": self.record.get("failed"), "quitting": self.quitting,
                 "idle_seconds": round(time.monotonic() - self.activity, 1), "desktop": self.record["desktop"]}
        if running and pid:
            console = ps.console_window(pid)
            game = ps.game_window(pid)
            state.update(console_window=bool(console), game_window=bool(game),
                         hung=bool(game and ps.user32.IsHungAppWindow(game)))
        return state

    def op_send(self, args: dict) -> dict:
        commands = [str(command) for command in args.get("commands") or []]
        attempts = int(args.get("attempts", 6))
        with self.lock:
            pid = self._pid()
            if not pid or not self._alive():
                raise ps.Failure("the game is not running")
            hwnd = ps.console_window(pid)
            if not hwnd:
                return {"delivered": [False] * len(commands), "error": "the game has no console window yet"}
            delivered = []
            for command in commands:
                ok = self.send_one(hwnd, command, attempts)
                delivered.append(ok)
                if not ok:
                    break  # what follows a lost line is not sent
            delivered += [False] * (len(commands) - len(delivered))
            return {"delivered": delivered}

    def op_capture(self, args: dict) -> dict:
        destination = Path(args["path"])
        with self.lock:
            pid = self._pid()
            if not pid or not self._alive():
                raise ps.Failure("the game is not running")
            hwnd = ps.game_window(pid)
            if not hwnd:
                raise ps.Failure("the game has no window yet")
            if self.watch_health and self.health is not None:
                self.health.before_window(hwnd)
            picture, details = print_window(hwnd)
            if not details["black"]:
                destination.parent.mkdir(parents=True, exist_ok=True)
                picture.save(destination)
                details["file"] = str(destination)
            return details

    def op_modules(self, args: dict) -> list[str]:
        pid = self._pid()
        return ps.modules_of(pid) if (pid and self._alive()) else []

    def op_ping(self, args: dict) -> dict:
        return {"pong": True, "protocol": PROTOCOL}

    def handle(self, request: dict) -> None:
        request_id = request.get("id")
        operation = request.get("op")
        args = request.get("args") or {}
        self.activity = time.monotonic()
        handler = {"state": self.op_state, "send": self.op_send, "capture": self.op_capture,
                   "modules": self.op_modules, "ping": self.op_ping,
                   "detach": self.op_detach, "quit": self.quit}.get(operation)
        if handler is None:
            emit({"id": request_id, "ok": False, "error": f"unknown operation {operation!r}"})
            return
        try:
            emit({"id": request_id, "ok": True, "result": handler(args)})
        except ps.Failure as error:
            emit({"id": request_id, "ok": False, "error": str(error), "failure": True})
        except Exception as error:  # noqa: BLE001
            emit({"id": request_id, "ok": False, "error": f"{type(error).__name__}: {error}"})
            log(traceback.format_exc())


def main(argv: list[str]) -> int:
    global _CHANNEL
    _CHANNEL = sys.stdout.buffer
    sys.stdout = sys.stderr  # stray prints must not reach the protocol channel
    if len(argv) != 2 or argv[0] != "--config":
        log("usage: mcp_host.py --config <host-config.json>")
        return 2
    config = json.loads(Path(argv[1]).read_text(encoding="utf-8"))
    host = Host(config)
    try:
        info = host.attach() if host.attached else host.launch()
        emit({"event": "launched", **info})
    except Exception as error:  # noqa: BLE001
        emit({"event": "launch_failed", "error": f"{error}"})
        log(traceback.format_exc())
        return 1
    work: queue.Queue = queue.Queue()

    def worker():
        while True:
            request = work.get()
            if request is None:
                return
            host.handle(request)

    threading.Thread(target=worker, name="host-worker", daemon=True).start()

    def leave_after_end():
        # The monitor may end the game (idle, failure, the game's own exit) while this thread waits on stdin: the
        # server closes the pipe on the "ended" event; if it does not, leave anyway.
        host.ended.wait()
        time.sleep(30)
        os._exit(0)

    threading.Thread(target=leave_after_end, name="host-leave", daemon=True).start()
    for raw in sys.stdin.buffer:
        try:
            request = json.loads(raw.decode("utf-8"))
        except ValueError:
            continue
        if isinstance(request, dict):
            work.put(request)
        if host.ended.is_set():
            break
    if not host.ended.is_set():
        if host.detach_on_eof:
            log("the server closed the connection: detaching without closing the game")
            host.op_detach({"reason": "the MCP server closed the connection"})
        else:
            log("the server closed the connection: quitting the game")
            host.quit({"reason": "the MCP server closed the connection"})
    work.put(None)
    host.ended.wait(host.quit_timeout + 120)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
