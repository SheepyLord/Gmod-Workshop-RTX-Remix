"""The test copies the GMod MCP server may drive, the shared PoC lock, and what the server left in a copy.

Milestone 1 drives test copies only (the user, 2026-12-16): the PoC and the branch copies a person lists in the
main checkout's git-ignored out/gmod_mcp/copies.json. A folder Steam's own appmanifest_4000.acf names is the
user's game and is refused, as is poc_session's field root. Every game takes the shared GPU lock
out/r10/poc.lock of the main checkout, with the protocol the other drivers use (the file's existence is the lock,
its text names the owner). See mcp_copies.py.md.
"""
from __future__ import annotations

import ctypes
import datetime as _dt
import json
import os
import re
import subprocess
import sys
import time
import uuid
from ctypes import wintypes
from pathlib import Path

HERE = Path(__file__).resolve().parent
TOOLS = HERE.parent
REPO = TOOLS.parent
if str(TOOLS) not in sys.path:
    sys.path.insert(0, str(TOOLS))
import poc_session  # noqa: E402  (tools/poc_session.py: the PoC driver whose helpers the host reuses)

LOCK_TASK = "gmod-mcp"
NAME_RE = re.compile(r"^[a-z][a-z0-9_-]{0,31}$")


def now() -> str:
    return _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def main_checkout(repo: Path = REPO) -> Path:
    """The main checkout of this repository (worktrees share its out/ for the lock and the copies list)."""
    try:
        common = subprocess.run(["git", "rev-parse", "--path-format=absolute", "--git-common-dir"], cwd=repo,
                                capture_output=True, text=True, timeout=20,
                                creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
        if common.returncode == 0 and common.stdout.strip():
            return Path(common.stdout.strip()).parent
    except (OSError, subprocess.SubprocessError):
        pass
    return repo


def state_folder(main: Path | None = None) -> Path:
    """out/gmod_mcp in the main checkout: the copies list, sessions' evidence and the ledger of leftovers."""
    return (main or main_checkout()) / "out" / "gmod_mcp"


def lock_path(main: Path | None = None) -> Path:
    return (main or main_checkout()) / "out" / "r10" / "poc.lock"


# ---------------------------------------------------------------- the copies

def known_copies(main: Path | None = None, environ: dict | None = None) -> dict[str, Path]:
    """Name -> game root. 'poc' is poc_session's default PoC; out/gmod_mcp/copies.json in the main checkout
    ({"copies": {"main": "<root>", ...}}) and the environment variable GMOD_MCP_COPIES (the same JSON, or a path
    to such a file) add or replace entries. Paths are kept out of tracked files (AGENTS.md rule 10)."""
    environ = os.environ if environ is None else environ
    copies: dict[str, Path] = {"poc": Path(poc_session.DEFAULT_ROOT)}
    sources = [state_folder(main) / "copies.json"]
    extra = environ.get("GMOD_MCP_COPIES", "").strip()
    for source in sources + ([extra] if extra else []):
        try:
            if isinstance(source, str) and source.lstrip().startswith("{"):
                data = json.loads(source)
            else:
                data = json.loads(Path(source).read_text(encoding="utf-8"))
        except (OSError, ValueError):
            continue
        for name, root in (data.get("copies") or {}).items() if isinstance(data, dict) else []:
            if isinstance(name, str) and NAME_RE.match(name) and isinstance(root, str) and root:
                copies[name] = Path(root)
    return copies


def refusal(root: Path) -> str | None:
    """Why the server may not drive this folder, or None. Milestone 1: test copies only."""
    try:
        resolved = root.resolve()
    except OSError:
        resolved = root
    if not (root / "garrysmod").is_dir():
        return f"{root} is not a Garry's Mod folder (no garrysmod folder)"
    executable = poc_session.game_executable(root)
    if not executable.is_file():
        return f"{root} has no 64-bit game ({executable.name} is missing)"
    if poc_session.steam_managed(root):
        return ("this folder is the install Steam manages (your own game): milestone 1 drives test copies only "
                "(the PoC and the branch copies)")
    try:
        if resolved == Path(poc_session.FIELD_ROOT).resolve():
            return "this is the field install (your own game): milestone 1 drives test copies only"
    except OSError:
        pass
    return None


def resolve(copy: str | None = None, root: str | None = None, main: Path | None = None) -> tuple[str, Path]:
    """The copy's name and root for a tool's `copy` or `root` argument; raises ValueError with the reason."""
    copies = known_copies(main)
    if root:
        path = Path(root)
        if not path.is_absolute():
            raise ValueError("root must be an absolute path")
        name = next((key for key, value in copies.items() if _same(value, path)), "custom")
    else:
        name = copy or "poc"
        if name not in copies:
            raise ValueError(f"unknown copy '{name}': known are {', '.join(sorted(copies))} "
                             "(add others in the main checkout's out/gmod_mcp/copies.json)")
        path = copies[name]
    reason = refusal(path)
    if reason:
        raise ValueError(reason)
    return name, path


def _same(a: Path, b: Path) -> bool:
    try:
        return os.path.normcase(str(a.resolve())) == os.path.normcase(str(b.resolve()))
    except OSError:
        return os.path.normcase(str(a)) == os.path.normcase(str(b))


def _read_json(path: Path):
    try:
        return json.loads(path.read_text(encoding="utf-8-sig"))
    except (OSError, ValueError):
        return None


def describe(root: Path) -> dict:
    """What a copy holds and runs, read only: its game, the loader's bootstrap, config and deployment, the last
    start's activation, and games of this folder that run now."""
    executable = poc_session.game_executable(root)
    info: dict = {"root": str(root), "refused": refusal(root), "executable": executable.name if executable.is_file() else None,
                  "layout": "main" if executable.name.lower() == "gmod_win64.exe" else "x86-64"}
    bootstrap = [name for name in ("winmm.dll", "wsock32.dll") if (root / "bin" / "win64" / name).is_file()]
    info["loader_bootstrap"] = bootstrap
    config = _read_json(root / "native-loader" / "config.json")
    if isinstance(config, dict):
        allow = config.get("allow") or {}
        info["loader_config"] = {"enabled": config.get("enabled"), "remix": (config.get("remix") or {}).get("enabled"),
                                 "local_packages": len(allow.get("local") or []),
                                 "workshop_items": len(allow.get("workshop") or []),
                                 "subscribed_content": allow.get("subscribed_content")}
    state = _read_json(root / "native-loader" / "state.json")
    if isinstance(state, dict):
        current = state.get("current") if isinstance(state.get("current"), dict) else {}
        packages = current.get("packages") or []
        info["deployed"] = {"generation": current.get("generation"),
                            "packages": [f"{item.get('id')} {item.get('version')}" for item in packages
                                         if isinstance(item, dict)]}
    status = _read_json(root / "garrysmod" / "data" / "native-loader" / "status.json")
    if isinstance(status, dict):
        activation = status.get("activation") or {}
        runtime = activation.get("runtime") if isinstance(activation.get("runtime"), dict) else {}
        info["last_start"] = {"outcome": activation.get("outcome"), "reason": activation.get("reason"),
                              "runtime_version": runtime.get("version"), "loader_version": status.get("loader_version")}
    info["rtx_ready"] = bool(bootstrap) and bool(info.get("deployed", {}).get("packages")) and \
        (info.get("loader_config") or {}).get("remix") is not False
    info["running_games"] = poc_session.game_processes(root) if executable.is_file() else []
    return info


# ---------------------------------------------------------------- processes

STILL_ACTIVE = 259
_kernel32 = ctypes.WinDLL("kernel32", use_last_error=True) if os.name == "nt" else None
if _kernel32 is not None:
    _kernel32.OpenProcess.restype = wintypes.HANDLE
    _kernel32.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
    _kernel32.GetExitCodeProcess.argtypes = [wintypes.HANDLE, ctypes.POINTER(wintypes.DWORD)]
    _kernel32.CloseHandle.argtypes = [wintypes.HANDLE]


def pid_alive(pid: int) -> bool:
    if _kernel32 is None or not isinstance(pid, int) or pid <= 0:
        return False
    handle = _kernel32.OpenProcess(0x1000, False, pid)  # PROCESS_QUERY_LIMITED_INFORMATION
    if not handle:
        return False
    try:
        code = wintypes.DWORD()
        return bool(_kernel32.GetExitCodeProcess(handle, ctypes.byref(code))) and code.value == STILL_ACTIVE
    finally:
        _kernel32.CloseHandle(handle)


# ---------------------------------------------------------------- the shared lock

class LockBusy(Exception):
    def __init__(self, holder: dict):
        super().__init__(f"the PoC lock is held: {holder}")
        self.holder = holder


class PocLock:
    """out/r10/poc.lock as the other drivers use it: created exclusively, its text the owner's JSON, removed by its
    owner only. A lock of this tool whose process is gone (the server was killed) is moved aside, never deleted;
    another task's lock is never touched, only reported."""

    def __init__(self, path: Path, task: str = LOCK_TASK):
        self.path = path
        self.owner = json.dumps({"task": task, "pid": os.getpid(), "token": uuid.uuid4().hex, "started": now()})
        self.held = False

    def holder(self) -> dict | None:
        try:
            text = self.path.read_text(encoding="utf-8")
        except FileNotFoundError:
            return None
        except OSError as error:
            return {"unreadable": str(error)}
        try:
            value = json.loads(text)
            value = value if isinstance(value, dict) else {"text": text[:200]}
        except ValueError:
            value = {"text": text[:200]}
        if isinstance(value.get("pid"), int):
            value["alive"] = pid_alive(value["pid"])
        return value

    def acquire(self, wait_seconds: float = 0.0, games_running=lambda: False, stop=lambda: False) -> None:
        """Takes the lock, waiting up to `wait_seconds`; `stop()` true (the server is ending, the call was cancelled)
        ends the wait at once with LockBusy."""
        self.path.parent.mkdir(parents=True, exist_ok=True)
        deadline = time.monotonic() + max(0.0, wait_seconds)
        while True:
            try:
                with self.path.open("x", encoding="utf-8") as stream:
                    stream.write(self.owner)
                self.held = True
                return
            except FileExistsError:
                holder = self.holder() or {}
                if self._own_stale(holder) and not games_running():
                    aside = self.path.with_name(f"{self.path.name}.stale-{LOCK_TASK}-{now().replace(':', '')}")
                    try:
                        os.replace(self.path, aside)
                        continue
                    except OSError:
                        pass
                if time.monotonic() >= deadline or stop():
                    raise LockBusy(holder) from None
                for _ in range(8):
                    time.sleep(0.25)
                    if stop():
                        raise LockBusy(holder) from None

    @staticmethod
    def _own_stale(holder: dict) -> bool:
        return str(holder.get("task", "")).startswith(LOCK_TASK) and holder.get("alive") is False

    def release(self) -> bool:
        if not self.held:
            return False
        self.held = False
        try:
            if self.path.read_text(encoding="utf-8") == self.owner:
                self.path.unlink()
                return True
        except OSError:
            pass
        return False


# ---------------------------------------------------------------- what the server left in a copy

class Ledger:
    """The files and folders a session put into a copy, kept in out/gmod_mcp/ledger/<copy>.json until they are
    removed, so a server that was killed has them removed at the copy's next start. Paths are relative to the
    game root and must lie under the places this tool writes."""

    ALLOWED = (
        re.compile(r"garrysmod/data/gmod_mcp(/[^:]*)?"),
        re.compile(r"garrysmod/addons/gmod_mcp_live(/[^:]*)?"),
        re.compile(r"garrysmod/lua/bin/gm(cl|sv)_[a-z][a-z0-9_]*_b\d+_win64\.dll"),
        re.compile(r"garrysmod/screenshots/gmod_mcp_[A-Za-z0-9_-]+\.jpg"),
        re.compile(r"garrysmod/data/rtx_debug/(requests|results)/m[0-9a-f]{16}\.json"),
        re.compile(r"garrysmod/data/rtx_agent/mcp_[A-Za-z0-9_]+\.json"),
    )

    def __init__(self, folder: Path, copy: str, root: Path):
        self.file = folder / "ledger" / f"{copy}.json"
        self.root = root

    @classmethod
    def allowed(cls, relative: str) -> bool:
        relative = relative.replace("\\", "/")
        if not relative or ".." in relative.split("/") or relative.startswith("/") or ":" in relative:
            return False
        return any(pattern.fullmatch(relative) for pattern in cls.ALLOWED)

    def entries(self) -> list[str]:
        data = _read_json(self.file)
        if not isinstance(data, dict) or not _same(Path(data.get("root", "")), self.root):
            return []
        return [entry for entry in data.get("paths", []) if isinstance(entry, str)]

    def add(self, relative: str) -> None:
        relative = relative.replace("\\", "/")
        if not self.allowed(relative):
            raise ValueError(f"not a path this tool may leave in a copy: {relative}")
        paths = self.entries()
        if relative not in paths:
            paths.append(relative)
            self._write(paths)

    def _write(self, paths: list[str]) -> None:
        self.file.parent.mkdir(parents=True, exist_ok=True)
        temporary = self.file.with_suffix(".tmp")
        temporary.write_text(json.dumps({"root": str(self.root), "paths": paths}, indent=1), encoding="utf-8")
        os.replace(temporary, self.file)

    def clean(self, keep_into: Path | None = None) -> dict:
        """Removes every listed path (a folder with what is in it); `keep_into` first gets a copy of the live
        add-on and of screenshots. Returns what was removed and what could not be (a module still loaded)."""
        import shutil
        removed, failed = [], []
        remaining = []
        for relative in self.entries():
            path = self.root / relative
            if not self.allowed(relative):
                failed.append({"path": relative, "error": "not an allowed path"})
                continue
            try:
                if keep_into is not None and path.exists() and (relative.startswith("garrysmod/addons/gmod_mcp_live")
                                                                or relative.startswith("garrysmod/screenshots/")):
                    target = keep_into / Path(relative).name
                    if path.is_dir():
                        shutil.copytree(path, target, dirs_exist_ok=True)
                    else:
                        target.parent.mkdir(parents=True, exist_ok=True)
                        shutil.copy2(path, target)
                if path.is_dir():
                    shutil.rmtree(path)
                elif path.exists():
                    path.unlink()
                removed.append(relative)
            except OSError as error:
                failed.append({"path": relative, "error": str(error)})
                remaining.append(relative)
        self._write(remaining) if remaining else self.file.unlink(missing_ok=True)
        return {"removed": removed, "failed": failed}
