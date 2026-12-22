"""Tests of mcp_host.py without a game: request dispatch and errors on the protocol channel, the usage check, and a
launch refused before anything starts."""
import io
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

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


class Usage(unittest.TestCase):
    def test_usage(self):
        saved_stdout = sys.stdout
        try:
            self.assertEqual(mcp_host.main([]), 2)
        finally:
            sys.stdout = saved_stdout


if __name__ == "__main__":
    unittest.main()
