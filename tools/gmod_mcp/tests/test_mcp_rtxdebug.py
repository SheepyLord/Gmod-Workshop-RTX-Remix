"""Tests of mcp_rtxdebug.py: the request it writes, how answers are checked, gates named, and the request cycle
against a stand-in game (no game, no debug module)."""
import json
import os
import tempfile
import unittest
from pathlib import Path

import mcp_rtxdebug

tempfile.tempdir = str(Path(__file__).resolve().parents[3] / 'out' / 'tmp')  # AGENTS.md rule 9, whatever TEMP says
os.makedirs(tempfile.tempdir, exist_ok=True)


class Shapes(unittest.TestCase):
    def test_request_body(self):
        body = mcp_rtxdebug.request_body("m0123456789abcdef", "Engine.Entities", ["client", "prop_physics", 0, 10], 77)
        self.assertEqual(body, {"id": "m0123456789abcdef", "method": "Engine.Entities",
                                "args": ["client", "prop_physics", 0, 10], "process_id": 77})
        for bad in ("os.exit", "Engine", "Engine.", "Foo.Bar", "Status;x", "Lua.Eval()", ""):
            with self.assertRaises(ValueError):
                mcp_rtxdebug.request_body("m1", bad, [], 1)
        with self.assertRaises(ValueError):
            mcp_rtxdebug.request_body("m1", "Status", {"a": 1}, 1)

    def test_new_ids_match_the_ledger(self):
        import mcp_copies
        request_id = mcp_rtxdebug.new_id()
        self.assertTrue(mcp_copies.Ledger.allowed(f"garrysmod/data/rtx_debug/requests/{request_id}.json"))

    def test_decode_response(self):
        good = json.dumps({"id": "m1", "process_id": 5, "ok": True, "result": 1})
        self.assertEqual(mcp_rtxdebug.decode_response(good, "m1", 5)["result"], 1)
        with self.assertRaises(RuntimeError):
            mcp_rtxdebug.decode_response(good, "m2", 5)
        with self.assertRaises(RuntimeError):
            mcp_rtxdebug.decode_response(good, "m1", 6)
        with self.assertRaises(ValueError):
            mcp_rtxdebug.decode_response("{", "m1", 5)

    def test_gate_names(self):
        self.assertIn("developer gate", mcp_rtxdebug.gate_of("Lua.Eval needs the developer gate: -insecure, ..."))
        self.assertIn("developer gate", mcp_rtxdebug.gate_of("sv_cheats is 0"))
        self.assertIn("ADR 0234", mcp_rtxdebug.gate_of("Remix rejected the config value"))
        self.assertIsNone(mcp_rtxdebug.gate_of("no such material"))
        self.assertIsNone(mcp_rtxdebug.gate_of(None))

    def test_developer_gate(self):
        self.assertTrue(mcp_rtxdebug.developer_gate({"ok": True, "result": {"can_mutate": True}}))
        self.assertFalse(mcp_rtxdebug.developer_gate({"ok": True, "result": {"can_mutate": False}}))
        self.assertIsNone(mcp_rtxdebug.developer_gate({"ok": False}))
        self.assertIsNone(mcp_rtxdebug.developer_gate(None))


class FakeSession:
    """Answers rtx_debug_request like the debug module's add-on, or says the command is unknown."""

    def __init__(self, root: Path, answer=None, unknown=False):
        self.root, self.pid, self.answer, self.unknown = root, 4321, answer, unknown
        self.sent, self.log = [], ""

    def log_size(self):
        return len(self.log)

    def running(self):
        return True

    def saw_unknown_command(self, name, offset):
        return self.unknown and f'Unknown command: {name}' in self.log[offset:]

    def send(self, commands):
        self.sent += commands
        request_id = commands[0].split()[1]
        folder = self.root / "garrysmod" / "data" / "rtx_debug"
        request = json.loads((folder / "requests" / f"{request_id}.json").read_text(encoding="utf-8"))
        assert request["process_id"] == self.pid
        if self.unknown:
            self.log += "Unknown command: rtx_debug_request\n"
        elif self.answer is not None:
            body = dict(self.answer, id=request_id, process_id=self.pid, protocol=1)
            (folder / "results").mkdir(parents=True, exist_ok=True)
            (folder / "results" / f"{request_id}.json").write_text(json.dumps(body), encoding="utf-8")
        return [True]


class Cycle(unittest.TestCase):
    def test_answer_and_cleanup(self):
        with tempfile.TemporaryDirectory() as folder:
            session = FakeSession(Path(folder), {"ok": True, "result": {"can_mutate": True}})
            answer = mcp_rtxdebug.call(session, "Status", [], timeout=5)
            self.assertTrue(answer["ok"])
            self.assertTrue(session.sent[0].startswith("rtx_debug_request m"))
            data = Path(folder) / "garrysmod" / "data" / "rtx_debug"
            self.assertEqual(list((data / "requests").iterdir()), [])
            self.assertEqual(list((data / "results").iterdir()), [])

    def test_refusal_names_the_gate(self):
        with tempfile.TemporaryDirectory() as folder:
            session = FakeSession(Path(folder), {"ok": False, "error": "needs the developer gate"})
            answer = mcp_rtxdebug.call(session, "Lua.Eval", ["menu", "return 1"], timeout=5)
            self.assertFalse(answer["ok"])
            self.assertIn("developer gate", answer["gate"])

    def test_module_missing(self):
        with tempfile.TemporaryDirectory() as folder:
            answer = mcp_rtxdebug.call(FakeSession(Path(folder), unknown=True), "Status", [], timeout=5)
            self.assertTrue(answer["missing"])
            self.assertIn("ADR 0349", answer["error"])

    def test_no_answer(self):
        with tempfile.TemporaryDirectory() as folder:
            answer = mcp_rtxdebug.call(FakeSession(Path(folder)), "Status", [], timeout=0.3)
            self.assertTrue(answer["missing"])


if __name__ == "__main__":
    unittest.main()
