"""Tests of mcp_modules.py: names, the compiler's command line, build numbers, refusals, and (where Visual Studio's
x64 compiler is installed) the template compiled against third_party/gmod/include."""
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import mcp_modules

tempfile.tempdir = str(Path(__file__).resolve().parents[3] / 'out' / 'tmp')  # AGENTS.md rule 9, whatever TEMP says
os.makedirs(tempfile.tempdir, exist_ok=True)


class Names(unittest.TestCase):
    def test_command(self):
        command, dll = mcp_modules.build_command("cl", "greeter", 3, "server")
        self.assertEqual(dll, "gmsv_greeter_b3_win64.dll")
        self.assertIn("/MT", command)          # no runtime DLL the game may lack
        self.assertIn("/LD", command)
        self.assertIn("/FIgmod_mcp_build.h", command)
        self.assertIn(f"/I{mcp_modules.INCLUDE}", command)
        self.assertEqual(mcp_modules.build_command("cl", "x", 1, "client")[1], "gmcl_x_b1_win64.dll")

    def test_bad_names_and_realms(self):
        for name in ("", "Greeter", "1x", "a-b", "a.b", "a/b", "x" * 25, "../x"):
            with self.assertRaises(ValueError):
                mcp_modules.build_command("cl", name, 1, "server")
        with self.assertRaises(ValueError):
            mcp_modules.build_command("cl", "x", 1, "menu")

    def test_the_include_folder_is_the_vendored_one(self):
        self.assertTrue((mcp_modules.INCLUDE / "GarrysMod" / "Lua" / "Interface.h").is_file())
        self.assertTrue(mcp_modules.TEMPLATE.is_file())

    def test_build_numbers(self):
        class Session:
            modules = [{"name": "a", "build": 1}, {"name": "a", "build": 2}, {"name": "b", "build": 1}]
        self.assertEqual(mcp_modules.next_build(Session, "a"), 3)
        self.assertEqual(mcp_modules.next_build(Session, "c"), 1)

    def test_on_another_server_only_a_client_module(self):
        class Session:
            mode = "client"
            modules = []
        answer = mcp_modules.build(Session, "x", "server")
        self.assertFalse(answer["ok"])
        self.assertIn("server realm", answer["refused"])
        Session.mode = "menu"
        self.assertIn("wait for a map", mcp_modules.build(Session, "x", "client")["refused"])

    def test_a_client_module_builds_on_another_server(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)

            class Ledger:
                def __init__(self):
                    self.entries = []

                def add(self, path):
                    self.entries.append(path)

            class Session:
                mode, modules, ledger = "client", [], Ledger()
                evidence, root = Path(folder) / "evidence", Path(folder) / "copy"

            def fake_compile(where, name, number, realm, source):
                dll = f"gmcl_{name}_b{number}_win64.dll"
                where.mkdir(parents=True, exist_ok=True)
                (where / dll).write_bytes(b"MZ")
                return {"ok": True, "file": dll, "output": "", "compile_seconds": 0.1}

            with mock.patch.object(mcp_modules, "compile_module", fake_compile):
                answer = mcp_modules.build(Session, "x", "client")
            self.assertTrue(answer["ok"], answer)
            self.assertTrue((root / "copy" / "garrysmod" / "lua" / "bin" / "gmcl_x_b1_win64.dll").is_file())
            self.assertEqual(Session.ledger.entries, ["garrysmod/lua/bin/gmcl_x_b1_win64.dll"])
            self.assertEqual(Session.modules[0]["module"], "x_b1")

    def test_load_without_a_build(self):
        class Session:
            modules = []
        self.assertFalse(mcp_modules.load(Session, "nothing")["ok"])


def compiler_available():
    if os.name != "nt" or os.environ.get("GMOD_MCP_SKIP_COMPILE") == "1":
        return False
    try:
        mcp_modules.compiler(mcp_modules.compiler_environment())
        return True
    except Exception:  # noqa: BLE001
        return False


@unittest.skipUnless(compiler_available(), "no MSVC x64 compiler here")
class Compile(unittest.TestCase):
    def test_template_compiles_and_exports_the_entry_points(self):
        with tempfile.TemporaryDirectory() as folder:
            result = mcp_modules.compile_module(Path(folder) / "b1", "unittest", 1, "server")
            self.assertTrue(result["ok"], result["output"])
            data = (Path(folder) / "b1" / result["file"]).read_bytes()
            self.assertEqual(data[:2], b"MZ")
            self.assertIn(b"gmod13_open", data)
            self.assertIn(b"gmod13_close", data)

    def test_a_compile_error_is_reported(self):
        with tempfile.TemporaryDirectory() as folder:
            result = mcp_modules.compile_module(Path(folder) / "b1", "broken", 1, "client", "int main( {")
            self.assertFalse(result["ok"])
            self.assertIn("error", result["output"])


if __name__ == "__main__":
    unittest.main()
