"""Tests of mcp_copies.py: which folders may be driven, the shared lock's protocol and the ledger of leftovers."""
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import mcp_copies

tempfile.tempdir = str(Path(__file__).resolve().parents[3] / 'out' / 'tmp')  # AGENTS.md rule 9, whatever TEMP says
os.makedirs(tempfile.tempdir, exist_ok=True)


def fake_game(root: Path, layout="x86-64") -> Path:
    (root / "garrysmod").mkdir(parents=True)
    exe = root / "bin" / "win64" / "gmod.exe" if layout == "x86-64" else root / "gmod_win64.exe"
    exe.parent.mkdir(parents=True, exist_ok=True)
    exe.write_bytes(b"MZ")
    return root


class Copies(unittest.TestCase):
    def test_test_copy_is_allowed(self):
        with tempfile.TemporaryDirectory() as folder:
            root = fake_game(Path(folder) / "steamapps" / "common" / "GarrysMod_Test")
            self.assertIsNone(mcp_copies.refusal(root))

    def test_steam_managed_install_is_refused(self):
        with tempfile.TemporaryDirectory() as folder:
            library = Path(folder) / "steamapps"
            root = fake_game(library / "common" / "GarrysMod")
            (library / "appmanifest_4000.acf").write_text('"AppState"\n{\n\t"installdir"\t\t"GarrysMod"\n}\n',
                                                         encoding="utf-8")
            self.assertTrue(mcp_copies.is_field(root))
            self.assertIn("your own game", mcp_copies.refusal(root))
            self.assertIsNone(mcp_copies.refusal(root, allow_field=True))
            with self.assertRaises(ValueError):
                mcp_copies.resolve(root=str(root), main=Path(folder))
            self.assertEqual(mcp_copies.resolve(root=str(root), main=Path(folder), allow_field=True)[1], root)
            sibling = fake_game(library / "common" / "GarrysMod_PoC")
            self.assertFalse(mcp_copies.is_field(sibling))
            self.assertIsNone(mcp_copies.refusal(sibling))

    def test_find_main_pid(self):
        with tempfile.TemporaryDirectory() as folder:
            root = fake_game(Path(folder) / "game")
            with mock.patch.object(mcp_copies.poc_session, "game_processes", return_value=[101, 102, 103]), \
                 mock.patch.object(mcp_copies.poc_session, "console_window", side_effect=lambda p: 999 if p == 101 else None), \
                 mock.patch.object(mcp_copies, "pid_alive", return_value=True):
                self.assertEqual(mcp_copies.find_main_pid(root), 101)
                self.assertEqual(mcp_copies.find_main_pid(root, pid=101), 101)
                with self.assertRaises(ValueError):
                    mcp_copies.find_main_pid(root, pid=102)
            with mock.patch.object(mcp_copies.poc_session, "game_processes", return_value=[201, 202]), \
                 mock.patch.object(mcp_copies.poc_session, "console_window", return_value=555), \
                 mock.patch.object(mcp_copies, "pid_alive", return_value=True):
                with self.assertRaises(ValueError):
                    mcp_copies.find_main_pid(root)
                self.assertEqual(mcp_copies.find_main_pid(root, pid=202), 202)
            with mock.patch.object(mcp_copies.poc_session, "game_processes", return_value=[]):
                with self.assertRaises(ValueError):
                    mcp_copies.find_main_pid(root)

    def test_not_a_game(self):
        with tempfile.TemporaryDirectory() as folder:
            self.assertIn("not a Garry's Mod folder", mcp_copies.refusal(Path(folder)))
            (Path(folder) / "garrysmod").mkdir()
            self.assertIn("no 64-bit game", mcp_copies.refusal(Path(folder)))

    def test_known_copies_from_the_environment(self):
        with tempfile.TemporaryDirectory() as folder:
            copies = mcp_copies.known_copies(Path(folder), {"GMOD_MCP_COPIES": json.dumps(
                {"copies": {"dev": "K:/x/GarrysMod_Dev", "BAD NAME": "y", "empty": ""}})})
            self.assertIn("poc", copies)
            self.assertIn("field", copies)
            self.assertEqual(copies["dev"], Path("K:/x/GarrysMod_Dev"))
            self.assertNotIn("BAD NAME", copies)
            self.assertNotIn("empty", copies)

    def test_known_copies_from_the_file(self):
        with tempfile.TemporaryDirectory() as folder:
            state = Path(folder) / "out" / "gmod_mcp"
            state.mkdir(parents=True)
            (state / "copies.json").write_text(json.dumps({"copies": {"main": "M:/GarrysMod_Main"}}), encoding="utf-8")
            self.assertEqual(mcp_copies.known_copies(Path(folder), {})["main"], Path("M:/GarrysMod_Main"))

    def test_resolve(self):
        with tempfile.TemporaryDirectory() as folder:
            with self.assertRaises(ValueError):
                mcp_copies.resolve(copy="nope", main=Path(folder))
            with self.assertRaises(ValueError):
                mcp_copies.resolve(root="relative/path", main=Path(folder))
            root = fake_game(Path(folder) / "copy")
            name, path = mcp_copies.resolve(root=str(root), main=Path(folder))
            self.assertEqual((name, path), ("custom", root))

    def test_describe_reads_the_loader_state(self):
        with tempfile.TemporaryDirectory() as folder:
            root = fake_game(Path(folder) / "copy")
            (root / "native-loader").mkdir()
            (root / "native-loader" / "state.json").write_text(json.dumps(
                {"current": {"generation": 7, "packages": [{"id": "gmod-rtx-remix", "version": "1.2"}]}}), encoding="utf-8")
            info = mcp_copies.describe(root)
            self.assertEqual(info["deployed"], {"generation": 7, "packages": ["gmod-rtx-remix 1.2"]})
            self.assertEqual(info["layout"], "x86-64")
            self.assertFalse(info["rtx_ready"])  # no bootstrap


class Lock(unittest.TestCase):
    def test_exclusive_and_released_by_its_owner_only(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "r10" / "poc.lock"
            first, second = mcp_copies.PocLock(path), mcp_copies.PocLock(path)
            first.acquire()
            self.assertEqual(json.loads(path.read_text(encoding="utf-8"))["task"], "gmod-mcp")
            with self.assertRaises(mcp_copies.LockBusy) as caught:
                second.acquire(0)
            self.assertTrue(caught.exception.holder["alive"])   # this test's own process
            self.assertFalse(second.release())
            self.assertTrue(path.exists())
            self.assertTrue(first.release())
            self.assertFalse(path.exists())

    def test_another_tasks_lock_is_never_touched(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "poc.lock"
            text = json.dumps({"task": "VR-V1-Q", "pid": 999999, "token": "x"})
            path.write_text(text, encoding="utf-8")
            with self.assertRaises(mcp_copies.LockBusy):
                mcp_copies.PocLock(path).acquire(0)
            self.assertEqual(path.read_text(encoding="utf-8"), text)

    def test_own_stale_lock_is_moved_aside(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "poc.lock"
            path.write_text(json.dumps({"task": "gmod-mcp", "pid": 999999, "token": "old"}), encoding="utf-8")
            lock = mcp_copies.PocLock(path)
            with self.assertRaises(mcp_copies.LockBusy):  # while games of the copies still run
                lock.acquire(0, games_running=lambda: True)
            lock.acquire(0, games_running=lambda: False)
            self.assertTrue(lock.held)
            self.assertEqual(len(list(Path(folder).glob("poc.lock.stale-gmod-mcp-*"))), 1)
            lock.release()

    def test_a_stop_ends_the_wait(self):
        import time
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "poc.lock"
            path.write_text(json.dumps({"task": "another task", "pid": os.getpid()}), encoding="utf-8")
            began = time.monotonic()
            with self.assertRaises(mcp_copies.LockBusy):
                mcp_copies.PocLock(path).acquire(600, stop=lambda: time.monotonic() - began > 0.5)
            self.assertLess(time.monotonic() - began, 5)

    def test_pid_alive(self):
        self.assertTrue(mcp_copies.pid_alive(os.getpid()))
        self.assertFalse(mcp_copies.pid_alive(0))


class Ledger(unittest.TestCase):
    def test_allowed_paths(self):
        good = ["garrysmod/data/gmod_mcp", "garrysmod/data/gmod_mcp/in/x.txt", "garrysmod/addons/gmod_mcp_live",
                "garrysmod/lua/bin/gmsv_mcpcheck_b1_win64.dll", "garrysmod/lua/bin/gmcl_a_b12_win64.dll",
                "garrysmod/screenshots/gmod_mcp_s1_3.jpg", "garrysmod/data/rtx_agent/mcp_s1_2.json",
                "garrysmod/data/rtx_debug/requests/m0123456789abcdef.json"]
        bad = ["garrysmod/lua/bin/gmcl_rtxdebug_win64.dll", "garrysmod/lua/bin/gmsv_x_win64.dll",
               "garrysmod/data/gmod_mcp/../../cfg/config.cfg", "garrysmod/addons/other", "garrysmod/cfg/config.cfg",
               "/garrysmod/data/gmod_mcp", "C:/garrysmod/data/gmod_mcp", "garrysmod/screenshots/gm_construct0000.jpg",
               "garrysmod/data/rtx_agent/health.json", "", "garrysmod/data/gmod_mcpx"]
        for path in good:
            self.assertTrue(mcp_copies.Ledger.allowed(path), path)
        for path in bad:
            self.assertFalse(mcp_copies.Ledger.allowed(path), path)

    def test_add_and_clean(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder) / "game"
            live = root / "garrysmod" / "addons" / "gmod_mcp_live" / "lua"
            live.mkdir(parents=True)
            (live / "a.lua").write_text("print(1)", encoding="utf-8")
            shot = root / "garrysmod" / "screenshots" / "gmod_mcp_s1_1.jpg"
            shot.parent.mkdir(parents=True)
            shot.write_bytes(b"jpg")
            ledger = mcp_copies.Ledger(Path(folder) / "state", "test", root)
            with self.assertRaises(ValueError):
                ledger.add("garrysmod/cfg/config.cfg")
            ledger.add("garrysmod/addons/gmod_mcp_live")
            ledger.add("garrysmod/screenshots/gmod_mcp_s1_1.jpg")
            ledger.add("garrysmod/addons/gmod_mcp_live")
            self.assertEqual(len(ledger.entries()), 2)
            self.assertEqual(mcp_copies.Ledger(Path(folder) / "state", "test", Path(folder) / "elsewhere").entries(), [])
            kept = Path(folder) / "kept"
            result = ledger.clean(keep_into=kept)
            self.assertEqual(result["failed"], [])
            self.assertFalse((root / "garrysmod" / "addons" / "gmod_mcp_live").exists())
            self.assertFalse(shot.exists())
            self.assertTrue((kept / "gmod_mcp_live" / "lua" / "a.lua").exists())
            self.assertTrue((kept / "gmod_mcp_s1_1.jpg").exists())
            self.assertEqual(ledger.entries(), [])

    def test_clean_with_skip_prefixes_keeps_loaded_files_listed(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder) / "game"
            data = root / "garrysmod" / "data" / "gmod_mcp"
            data.mkdir(parents=True)
            (data / "bridge_sv.txt").write_text("--", encoding="utf-8")
            dll = root / "garrysmod" / "lua" / "bin" / "gmsv_demo_b1_win64.dll"
            dll.parent.mkdir(parents=True)
            dll.write_bytes(b"MZ")
            ledger = mcp_copies.Ledger(Path(folder) / "state", "field", root)
            ledger.add("garrysmod/data/gmod_mcp")
            ledger.add("garrysmod/lua/bin/gmsv_demo_b1_win64.dll")
            result = ledger.clean(skip_prefixes=("garrysmod/lua/bin/",))
            self.assertEqual(result["removed"], ["garrysmod/data/gmod_mcp"])
            self.assertEqual(result["skipped"], ["garrysmod/lua/bin/gmsv_demo_b1_win64.dll"])
            self.assertFalse(data.exists())
            self.assertTrue(dll.exists())
            self.assertEqual(ledger.entries(), ["garrysmod/lua/bin/gmsv_demo_b1_win64.dll"])


if __name__ == "__main__":
    unittest.main()
