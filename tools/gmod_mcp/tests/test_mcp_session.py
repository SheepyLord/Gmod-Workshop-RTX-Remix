"""Tests of mcp_session.py without a game: launch arguments, the console privacy filter, refusals, the host link
(with a stand-in host process) and the Lua file channel (with a stand-in game that answers requests)."""
import json
import os
import re
import sys
import tempfile
import textwrap
import time
import unittest
from pathlib import Path

import mcp_lua
import mcp_session

tempfile.tempdir = str(Path(__file__).resolve().parents[3] / 'out' / 'tmp')  # AGENTS.md rule 9, whatever TEMP says
os.makedirs(tempfile.tempdir, exist_ok=True)


class Arguments(unittest.TestCase):
    def test_single_player_default(self):
        args = mcp_session.arguments(mcp_session.Options())
        self.assertEqual(args[:5], ["-game", "garrysmod", "-multirun", "-console", "-condebug"])
        for part in ("-insecure", "-noworkshop", "-windowed"):
            self.assertIn(part, args)
        self.assertNotIn("-noaddons", args)   # RTX needs the package's add-ons
        self.assertNotIn("-nonativeloader", args)
        joined = " ".join(args)
        self.assertIn("+maxplayers 1", joined)
        self.assertIn("+sv_cheats 1", joined)
        self.assertTrue(joined.endswith("+map gm_construct"))

    def test_listen_host(self):
        joined = " ".join(mcp_session.arguments(mcp_session.Options(players=4, port=27037)))
        self.assertIn("+maxplayers 4 +sv_lan 1", joined)
        self.assertIn("+sv_cheats 0", joined)      # a listen server starts without cheats unless asked
        self.assertIn("-port 27037", joined)

    def test_joining_a_server(self):
        args = mcp_session.arguments(mcp_session.Options(connect="192.168.0.5:27015", map=None))
        self.assertNotIn("-insecure", args)      # an insecure client cannot join a secure server
        self.assertNotIn("+map", args)
        self.assertFalse(any(part.startswith("+sv_cheats") for part in args))

    def test_workshop_and_vanilla(self):
        args = mcp_session.arguments(mcp_session.Options(workshop=True, rtx=False))
        self.assertNotIn("-noworkshop", args)
        self.assertIn("-nonativeloader", args)
        self.assertNotIn("+map", args)            # the map waits for the Workshop mount (gmod_start sends it)

    def test_extra_arguments_are_checked(self):
        self.assertIn("+fps_max", mcp_session.arguments(mcp_session.Options(extra=["+fps_max", "60"])))
        for bad in ("+exec x;quit", "a b", '"x"', "+map\nx"):
            with self.assertRaises(ValueError):
                mcp_session.arguments(mcp_session.Options(extra=[bad]))

    def test_resolved_defaults(self):
        self.assertTrue(mcp_session.Options().resolved().insecure)
        self.assertTrue(mcp_session.Options().resolved().cheats)
        self.assertFalse(mcp_session.Options(players=2).resolved().cheats)
        self.assertFalse(mcp_session.Options(connect="x").resolved().insecure)
        self.assertTrue(mcp_session.Options(connect="x", insecure=True).resolved().insecure)

    def test_field_defaults_and_arguments(self):
        menu_field = mcp_session.Options(field=True, keep_display=True, workshop=True, visible=True, map=None)
        self.assertFalse(menu_field.resolved().insecure)
        self.assertFalse(menu_field.resolved().cheats)
        args = mcp_session.arguments(menu_field)
        self.assertEqual(args[:5], ["-game", "garrysmod", "-multirun", "-console", "-condebug"])
        for absent in ("-windowed", "-w", "-h", "-noworkshop", "-insecure", "+sv_cheats", "+maxplayers", "+map"):
            self.assertNotIn(absent, args)
        explicit = mcp_session.Options(field=True, keep_display=True, workshop=True, visible=True,
                                       map="gm_construct", insecure=True, cheats=True)
        joined = " ".join(mcp_session.arguments(explicit))
        self.assertIn("-insecure", joined)
        self.assertIn("+sv_cheats 1", joined)
        self.assertIn("+maxplayers 1", joined)
        self.assertNotIn("+map", joined)   # Workshop mount sends the map after the menu comes up


LOG = textwrap.dedent('''\
    Map: gm_construct
    Clientside Lua startup!
    SomePlayer: hey what is up STEAM_0:1:12345
    [RTXDebug] DONE m0123456789abcdef
    Unknown command: nonexistent
    Can't use cheat command noclip in multiplayer, unless the server has sv_cheats set to 1.
    Can't change replicated ConVar sv_gravity from console of client, only server operator can change its value
    "sv_cheats" = "0" ( def. "0" ) replicated
    Player [U:1:999] joined, 76561198000000000
    [ERROR] gmod_mcp:1: attempt to index nil
    Unknown command: say: hi
    ''')


class Privacy(unittest.TestCase):
    def test_single_player_reads_everything_masked(self):
        lines, withheld = mcp_session.filter_lines(LOG, strict=False)
        self.assertEqual(withheld, 0)
        self.assertEqual(len(lines), len(LOG.splitlines()))
        joined = "\n".join(lines)
        self.assertNotRegex(joined, r"STEAM_0|\[U:1:|7656119")
        self.assertIn("SomePlayer: hey what is up <steamid>", joined)

    def test_multiplayer_reads_only_fixed_shapes(self):
        lines, withheld = mcp_session.filter_lines(LOG, strict=True)
        joined = "\n".join(lines)
        self.assertNotIn("SomePlayer", joined)
        self.assertNotIn("joined", joined)
        self.assertNotIn("say: hi", joined)  # a chat-like line in the shape of a refusal is not one
        for expected in ("Map: gm_construct", "Clientside Lua startup!", "[RTXDebug] DONE m0123456789abcdef",
                         "Unknown command: nonexistent", "Can't use cheat command noclip",
                         "only server operator", '"sv_cheats" = "0"', "[ERROR] gmod_mcp:1"):
            self.assertIn(expected, joined)
        self.assertEqual(withheld, len(LOG.splitlines()) - len(lines))

    def test_refusals(self):
        found = mcp_session.refusals_in(LOG)
        kinds = [(item["refusal"], item["name"]) for item in found]
        self.assertIn(("unknown_command", "nonexistent"), kinds)
        self.assertIn(("needs_sv_cheats", "noclip"), kinds)
        self.assertIn(("server_operator", "sv_gravity"), kinds)
        self.assertEqual(mcp_session.refusals_in('Unknown command "quoted_cmd"')[0]["name"], "quoted_cmd")
        self.assertEqual(mcp_session.refusals_in("lua_run_cl: Command is blocked!")[0]["refusal"], "blocked")


FAKE_HOST = textwrap.dedent('''\
    import json, sys
    out = sys.stdout
    out.write(json.dumps({"event": "launched", "pid": 4242, "desktop": "test"}) + "\\n"); out.flush()
    for line in sys.stdin:
        request = json.loads(line)
        if request["op"] == "ping":
            out.write(json.dumps({"id": request["id"], "ok": True, "result": {"pong": True}}) + "\\n")
        elif request["op"] == "quit":
            out.write(json.dumps({"event": "ended", "record": {"normal_quit": True}}) + "\\n")
            out.write(json.dumps({"id": request["id"], "ok": True, "result": {"normal_quit": True}}) + "\\n")
        else:
            out.write(json.dumps({"id": request["id"], "ok": False, "error": "nope", "failure": True}) + "\\n")
        out.flush()
    ''')


class Link(unittest.TestCase):
    def test_requests_events_and_errors(self):
        with tempfile.TemporaryDirectory() as folder:
            link = mcp_session.HostLink([sys.executable, "-I", "-c", FAKE_HOST], Path(folder) / "host.log", Path(folder))
            try:
                self.assertEqual(link.wait_event(("launched",), 20)["pid"], 4242)
                self.assertEqual(link.request("ping", timeout=20), {"pong": True})
                with self.assertRaises(mcp_session.HostError) as caught:
                    link.request("capture", timeout=20)
                self.assertTrue(caught.exception.failure)
                self.assertEqual(link.request("quit", timeout=20), {"normal_quit": True})
                self.assertEqual(link.event("ended")["record"], {"normal_quit": True})
            finally:
                link.close_input()
                link.process.wait(timeout=20)
                time.sleep(0.2)  # the reader thread sees the end of the stream
                link.process.stdout.close()
                link.log.close()
            with self.assertRaises(mcp_session.HostError):
                link.request("ping", timeout=5)


class Lock(unittest.TestCase):
    """The manager keeps the PoC lock from a session's creation (before its host exists) until it has ended."""

    def test_lock_follows_sessions(self):
        import mcp_copies
        with tempfile.TemporaryDirectory() as folder:
            manager = mcp_session.Manager(Path(folder) / "state")
            try:
                lock_file = Path(folder) / "r10" / "poc.lock"
                manager.poc_lock = mcp_copies.PocLock(lock_file)   # never the real lock
                session = manager.create("test", Path(folder) / "game", mcp_session.Options(), 0)
                self.assertTrue(lock_file.exists())
                self.assertIsNone(session.link)        # no host yet: still active
                manager.release_if_idle()
                self.assertTrue(lock_file.exists())
                with self.assertRaises(RuntimeError):  # one game per copy
                    manager.create("test", Path(folder) / "game", mcp_session.Options(), 0)
                session.mode = "ended"
                manager.release_if_idle()
                self.assertFalse(lock_file.exists())
                lock_file.write_text('{"task": "another task", "pid": 4}', encoding="utf-8")
                with self.assertRaises(mcp_copies.LockBusy):
                    manager.create("test", Path(folder) / "game", mcp_session.Options(), 0)
                self.assertEqual([s.id for s in manager.sessions.values() if s.active()], [])
                self.assertEqual(lock_file.read_text(encoding="utf-8"), '{"task": "another task", "pid": 4}')
                # A cancelled call stops waiting for the lock at once; an ending server starts nothing.
                began = time.monotonic()
                with self.assertRaises(mcp_copies.LockBusy):
                    manager.create("test", Path(folder) / "game", mcp_session.Options(), 600,
                                   cancelled=lambda: time.monotonic() - began > 0.3)
                self.assertLess(time.monotonic() - began, 5)
                lock_file.unlink()
                manager.stopping.set()
                with self.assertRaises(RuntimeError):
                    manager.create("test", Path(folder) / "game", mcp_session.Options(), 0)
                self.assertFalse(lock_file.exists())
            finally:
                manager.stopping.set()


class FakeManager:
    def __init__(self, folder):
        self.folder = folder


class Channel(unittest.TestCase):
    """Session.lua's file channel against a stand-in game that does what the wrapper does in GMod."""

    def make(self, folder, mode="singleplayer"):
        root = Path(folder) / "game"
        (root / "garrysmod" / "data").mkdir(parents=True)
        session = mcp_session.Session(FakeManager(Path(folder) / "state"), "s9", "test", root, mcp_session.Options())
        session.mode = mode
        session.sent, session.sources = [], []

        def send(commands):
            session.sent += commands
            for command in commands:
                match = re.search(r'gmod_mcp/in/([0-9a-f]{16})\.txt', command)
                if match:
                    request_id = match.group(1)
                    source = (session.data / "in" / f"{request_id}.txt").read_text(encoding="utf-8")
                    session.sources.append(source)
                    token = re.search(r'MCP_TOKEN, MCP_REALM = "[0-9a-f]+", "([0-9a-f]+)"', source).group(1)
                    body = {"id": request_id, "token": token, "ok": True, "n": 2, "values": ["answer", 42]}
                    (session.data / "out" / f"{request_id}.json").write_text(json.dumps(body), encoding="utf-8")
            return [True] * len(commands)

        session.send = send
        session.running = lambda: True
        session.log_size = lambda: 0
        session.log_text = lambda offset=0: ""
        return session

    def test_server_realm_round_trip(self):
        with tempfile.TemporaryDirectory() as folder:
            session = self.make(folder)
            answer = session.lua("server", "return 'answer', 42")
            self.assertTrue(answer["ok"], answer)
            self.assertEqual((answer["route"], answer["values"], answer["value"]), ("lua_run", ["answer", 42], "answer"))
            self.assertTrue(session.sent[0].startswith("lua_run "))
            self.assertEqual(list((session.data / "in").iterdir()), [])   # request and result are removed
            self.assertEqual(list((session.data / "out").iterdir()), [])

    def test_client_realm_uses_sendlua_in_a_hosted_game(self):
        with tempfile.TemporaryDirectory() as folder:
            session = self.make(folder, mode="listen_host")
            self.assertEqual(session.lua("client", "return 1")["route"], "sendlua")
            self.assertIn(":SendLua([[", session.sent[0])

    def test_refusals_and_silence(self):
        with tempfile.TemporaryDirectory() as folder:
            session = self.make(folder, mode="client")
            refused = session.lua("server", "return 1")
            self.assertFalse(refused["ok"])
            self.assertIn("operator", refused["refused"])
            self.assertEqual(session.sent, [])
            session.send = lambda commands: [True] * len(commands)   # a server that runs nothing
            quiet = session.lua("client", "return 1", timeout=0.3)
            self.assertFalse(quiet["ok"])
            self.assertIn("sv_allowcslua", quiet["refused"])

    def test_call_passes_arguments_as_json(self):
        with tempfile.TemporaryDirectory() as folder:
            session = self.make(folder)
            session.call("server", "World", {"radius": 5, "classes": ["^npc_"]})
            source = session.sources[0]
            self.assertIn('return GMODMCP.World(util.JSONToTable(', source)
            self.assertIn('{"a": {"radius": 5, "classes": ["^npc_"]}}', source)
            self.assertIn('file.Read("gmod_mcp/bridge_" .. (CLIENT and "cl" or "sv") .. ".txt", "DATA")', source)
            with self.assertRaises(ValueError):
                session.call("server", "os.execute")


class FieldAndAttach(unittest.TestCase):
    def test_log_origin_isolates_preexisting_console_log(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder) / "game"
            log = root / "garrysmod" / "console.log"
            log.parent.mkdir(parents=True)
            log.write_text("OLD LINE FROM PREVIOUS PLAY\n", encoding="utf-8")
            session = mcp_session.Session(FakeManager(Path(folder) / "state"), "s2", "field", root,
                                          mcp_session.Options(field=True))
            session.condebug = False
            session.log_origin = session.raw_log_size()
            self.assertEqual(session.log_size(), 0)
            self.assertEqual(session.log_text(), "")
            self.assertFalse(session.condebug)
            with log.open("a", encoding="utf-8", newline="\n") as stream:
                stream.write("Map: gm_flatgrass\n")
            self.assertGreater(session.log_size(), 0)
            self.assertTrue(session.condebug)
            self.assertEqual(session.log_text(), "Map: gm_flatgrass\n")
            self.assertEqual(session.current_map(), "gm_flatgrass")
            # File truncated smaller than log_origin resets cleanly.
            log.write_text("Fresh\n", encoding="utf-8", newline="\n")
            self.assertEqual(session.log_text(), "Fresh\n")

    def test_probe_mode_wait_map_bridge_and_detach_unload(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder) / "game"
            (root / "garrysmod" / "data").mkdir(parents=True)
            session = mcp_session.Session(FakeManager(Path(folder) / "state"), "s3", "field", root,
                                          mcp_session.Options(field=True))
            session.attached = True
            session.condebug = False
            session.write_bridge()
            calls = []
            boots = iter([10.0, 10.0, 25.0])

            def fake_call(realm, fn, argument=None, timeout=20.0):
                calls.append((realm, fn))
                if fn == "Hello" and realm == "server":
                    session.bridge_loaded = True
                    b = next(boots, 25.0)
                    session.bridge_map, session.bridge_boot = "gm_construct", b
                    return {"ok": True, "value": {"singleplayer": True, "map": "gm_construct", "boot": b}}
                if fn == "Hello" and realm == "client":
                    return {"ok": True, "value": {"map": "gm_construct", "width": 3840, "height": 2160}}
                if fn == "Unload":
                    return {"ok": True, "value": {"unloaded": True}}
                return {"ok": True, "value": {}}

            session.call = fake_call
            session.running = lambda: True
            probe = session.probe_mode()
            self.assertEqual(probe["mode"], "singleplayer")
            self.assertEqual(session.current_map(), "gm_construct")
            self.assertTrue(session.wait_map_bridge(10.0, timeout=5.0))
            self.assertEqual(session.bridge_boot, 25.0)
            host_ops = []
            session.convars["r_novis"] = "0"
            session.host = lambda op, args=None, timeout=30: host_ops.append((op, args)) or {
                "detached": True, "game_left_running": True}
            result = session.detach(restore=True, reason="unit")
            self.assertTrue(result["game_left_running"])
            self.assertIn(("client", "Unload"), calls)
            self.assertIn(("server", "Unload"), calls)
            self.assertEqual(host_ops[0][0], "detach")
            self.assertEqual(host_ops[0][1]["commands_before"], ['r_novis "0"'])
            self.assertFalse(session.data.exists())


if __name__ == "__main__":
    unittest.main()
