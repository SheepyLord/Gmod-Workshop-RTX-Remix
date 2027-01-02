"""Tests of mcp_host.py without a game: request dispatch and errors on the protocol channel, the usage check, and a
launch refused before anything starts."""
import io
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import mcp_host

tempfile.tempdir = str(Path(__file__).resolve().parents[3] / 'out' / 'tmp')  # AGENTS.md rule 9, whatever TEMP says
os.makedirs(tempfile.tempdir, exist_ok=True)


class Channel(io.BytesIO):
    def lines(self):
        return [json.loads(line) for line in self.getvalue().splitlines()]


class Dispatch(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.channel = Channel()
        self.saved = mcp_host._CHANNEL
        mcp_host._CHANNEL = self.channel
        self.host = mcp_host.Host({"root": str(Path(self.folder.name) / "game"),
                                   "evidence": str(Path(self.folder.name) / "evidence"), "arguments": ["-x", 1]})

    def tearDown(self):
        mcp_host._CHANNEL = self.saved
        self.folder.cleanup()

    def test_defaults(self):
        self.assertEqual(self.host.arguments, ["-x", "1"])
        self.assertEqual(self.host.idle_seconds, 1800)
        self.assertTrue((Path(self.folder.name) / "evidence").is_dir())

    def test_answers_and_errors(self):
        self.host.op_ping = lambda args: {"pong": True}

        def failing(args):
            raise mcp_host.ps.Failure("the game is not running")

        def broken(args):
            raise KeyError("path")

        self.host.op_capture = failing
        self.host.op_modules = broken
        for request in ({"id": 1, "op": "ping"}, {"id": 2, "op": "capture", "args": {"path": "x"}},
                        {"id": 3, "op": "modules"}, {"id": 4, "op": "format_c"}):
            self.host.handle(request)
        answers = {line["id"]: line for line in self.channel.lines()}
        self.assertEqual(answers[1], {"id": 1, "ok": True, "result": {"pong": True}})
        self.assertEqual(answers[2], {"id": 2, "ok": False, "error": "the game is not running", "failure": True})
        self.assertFalse(answers[3]["ok"])
        self.assertIn("KeyError", answers[3]["error"])
        self.assertIn("unknown operation", answers[4]["error"])

    def test_launch_refused_without_a_game(self):
        with self.assertRaises(Exception):
            self.host.launch()  # no game executable in the folder: nothing is started
        self.assertIsNone(self.host.process)

    def test_attach_and_field_defaults_and_detach(self):
        game = Path(self.folder.name) / "field_game"
        cfg = game / "garrysmod" / "cfg" / "config.cfg"
        cfg.parent.mkdir(parents=True)
        cfg.write_text('bind "w" "+forward"\n', encoding="utf-8")
        evidence = Path(self.folder.name) / "attach_ev"
        host = mcp_host.Host({"root": str(game), "evidence": str(evidence), "attach_pid": 4321, "field": True})
        self.assertTrue(host.attached)
        self.assertTrue(host.detach_on_eof)
        self.assertFalse(host.watch_health)
        self.assertFalse(host.settings_back_enabled)
        self.assertEqual(host.idle_seconds, 0)
        sent = []
        with mock.patch.object(mcp_host.mcp_copies, "pid_alive", return_value=True), \
             mock.patch.object(mcp_host.ps, "console_window", return_value=777), \
             mock.patch.object(host, "send_one", side_effect=lambda hwnd, cmd: sent.append(cmd) or True):
            host._backup_config()
            self.assertTrue((evidence / "config-before.cfg").is_file())
            record = host.quit({"reason": "test_quit", "commands_before": ['r_novis "0"']})
        self.assertTrue(record["detached"])
        self.assertTrue(record["game_left_running"])
        self.assertEqual(sent, ['r_novis "0"'])
        self.assertNotIn("quit", sent)
        self.assertTrue(any(line.get("event") == "ended" for line in self.channel.lines()))


class Usage(unittest.TestCase):
    def test_usage(self):
        saved_stdout = sys.stdout
        try:
            self.assertEqual(mcp_host.main([]), 2)
        finally:
            sys.stdout = saved_stdout


if __name__ == "__main__":
    unittest.main()
