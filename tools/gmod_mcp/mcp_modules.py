"""Binary modules built and loaded while the game runs, for the GMod MCP server.

An agent's C++ source (or module_template.cpp) is compiled with MSVC (the environment of tools/lib/VsDevEnv.psm1)
against the Lua interface headers in third_party/gmod/include into gmcl_/gmsv_<name>_b<n>_win64.dll, copied into
the copy's garrysmod/lua/bin and loaded with `require("<name>_b<n>")` in the realm, by the session's Lua route.
A loaded module stays loaded until its Lua state closes, so every build has a new file name and fills the same global
table <name>. The files are listed in the session's ledger and removed once the game has exited. On another player's
server a client module loads where that server allows client Lua (sv_allowcslua 1); its server realm is the
operator's. See mcp_modules.py.md.
"""
from __future__ import annotations

import os
import re
import shutil
import subprocess
import time
from pathlib import Path

import mcp_copies

HERE = mcp_copies.HERE
REPO = mcp_copies.REPO
TEMPLATE = HERE / "module_template.cpp"
INCLUDE = REPO / "third_party" / "gmod" / "include"
NAME_RE = re.compile(r"^[a-z][a-z0-9_]{0,23}$")
CREATE_NO_WINDOW = getattr(subprocess, "CREATE_NO_WINDOW", 0)
_ENVIRONMENT: dict | None = None


def compiler_environment() -> dict:
    """The MSVC x64 environment (vcvars64 through VsDevEnv.psm1), read once per server."""
    global _ENVIRONMENT
    if _ENVIRONMENT is None:
        module = mcp_copies.TOOLS / "lib" / "VsDevEnv.psm1"
        script = (f"Import-Module '{module}'; Enter-VsDevEnv; "
                  "Get-ChildItem Env: | ForEach-Object { $_.Name + '=' + $_.Value }")
        base = {name: value for name, value in os.environ.items() if name.upper() != "PSMODULEPATH"}
        done = subprocess.run(["powershell", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-Command",
                               script], capture_output=True, text=True, encoding="utf-8", errors="replace", env=base,
                              creationflags=CREATE_NO_WINDOW, timeout=240)
        if done.returncode != 0:
            raise RuntimeError("the MSVC environment could not be entered: " + (done.stderr or done.stdout)[-800:])
        environment = {}
        for line in done.stdout.splitlines():
            name, sep, value = line.partition("=")
            if sep and name:
                environment[name] = value
        _ENVIRONMENT = environment
    return _ENVIRONMENT


def compiler(environment: dict) -> str:
    path = next((value for name, value in environment.items() if name.upper() == "PATH"), "")
    found = shutil.which("cl", path=path)
    if not found:
        raise RuntimeError("cl.exe is not on the MSVC environment's PATH (Visual Studio 2022 Build Tools, x64)")
    return found


def build_command(cl: str, name: str, build: int, realm: str) -> tuple[list[str], str]:
    """The compiler's command line and the DLL's file name for one build."""
    if not NAME_RE.match(name):
        raise ValueError("module names are 1-24 characters of a-z, 0-9 and _, starting with a letter")
    if realm not in ("client", "server"):
        raise ValueError("a module is built for the client or the server realm")
    dll = f"{'gmcl' if realm == 'client' else 'gmsv'}_{name}_b{build}_win64.dll"
    command = [cl, "/nologo", "/std:c++17", "/O2", "/EHsc", "/MT", "/LD", "/W3", "/utf-8", "/DNDEBUG",
               f"/I{INCLUDE}", "/I.", "/FIgmod_mcp_build.h", "module.cpp", f"/Fe{dll}", "/link", "/NOLOGO",
               "/INCREMENTAL:NO"]
    return command, dll


def next_build(session, name: str) -> int:
    return 1 + max([record["build"] for record in session.modules if record["name"] == name] or [0])


def compile_module(folder: Path, name: str, number: int, realm: str, source: str | None = None) -> dict:
    """Writes the source and the build's forced header into `folder` and compiles the DLL there; returns
    {ok, file, output, compile_seconds}. Nothing is copied anywhere."""
    build_command("cl", name, number, realm)  # validates the name and the realm before anything is written
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "module.cpp").write_text(source if source is not None else TEMPLATE.read_text(encoding="utf-8"),
                                       encoding="utf-8")
    (folder / "gmod_mcp_build.h").write_text(f'#pragma once\n#define GMOD_MCP_MODULE_NAME "{name}"\n'
                                              f"#define GMOD_MCP_BUILD {number}\n", encoding="utf-8")
    environment = compiler_environment()
    command, dll = build_command(compiler(environment), name, number, realm)
    began = time.monotonic()
    done = subprocess.run(command, cwd=str(folder), capture_output=True, text=True, encoding="utf-8",
                          errors="replace", env=environment, creationflags=CREATE_NO_WINDOW, timeout=300)
    output = (done.stdout + done.stderr).strip()
    (folder / "build.log").write_text(output, encoding="utf-8")
    return {"ok": done.returncode == 0 and (folder / dll).is_file(), "file": dll, "output": output,
            "compile_seconds": round(time.monotonic() - began, 1)}


def build(session, name: str, realm: str, source: str | None = None) -> dict:
    """Compiles one build and copies it into the copy's lua/bin; returns what happened, compiler output included."""
    if session.mode not in ("singleplayer", "listen_host", "client"):
        return {"ok": False, "refused": "a module loads into a running game's Lua: wait for a map, or join a server",
                "mode": session.mode}
    if session.mode == "client" and realm == "server":
        return {"ok": False, "refused": "another player's server runs its own server realm: a gmsv_ module loads "
                                       "only in a game this copy hosts (realm client loads on this player's client)",
                "mode": session.mode}
    number = next_build(session, name)
    folder = session.evidence / "modules" / name / f"b{number}"
    compiled = compile_module(folder, name, number, realm, source)
    dll, output = compiled["file"], compiled["output"]
    result = {"name": name, "build": number, "realm": realm, "file": dll, "folder": str(folder),
              "compile_seconds": compiled["compile_seconds"]}
    if not compiled["ok"]:
        result.update(ok=False, stage="compile", output=output[-6000:])
        return result
    target = session.root / "garrysmod" / "lua" / "bin" / dll
    target.parent.mkdir(parents=True, exist_ok=True)
    session.ledger.add(f"garrysmod/lua/bin/{dll}")
    shutil.copy2(folder / dll, target)
    record = dict(result, module=f"{name}_b{number}", loaded=False)
    session.modules.append(record)
    result.update(ok=True, module=record["module"], warnings=[line for line in output.splitlines() if "warning" in line][:20])
    return result


def load(session, name: str, build_number: int | None = None) -> dict:
    """require()s a build (the newest by default) in its realm and lists what its table holds."""
    records = [record for record in session.modules if record["name"] == name]
    if build_number is not None:
        records = [record for record in records if record["build"] == build_number]
    if not records:
        return {"ok": False, "error": f"no build of {name} in this session"}
    record = records[-1]
    code = (f'require("{record["module"]}")\n'
            f'local t = _G["{name}"]\n'
            'local keys = {}\n'
            'if istable(t) then for k in pairs(t) do keys[#keys + 1] = tostring(k) end end\n'
            'table.sort(keys)\n'
            'return keys, istable(t) and isfunction(t.Build) and t.Build() or nil')
    answer = session.lua(record["realm"], code, timeout=30)
    if answer.get("ok"):
        record["loaded"] = True
    answer["module"] = record["module"]
    return answer
