"""Tests of mcp_tools.py without a game: the tool list, argument checks, what another server refuses (server
actions, cheats), the player's keys and chat there, the live add-on's paths, and the bridges' Lua compiling."""
import json
import os
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

import mcp_protocol as proto
import mcp_tools

tempfile.tempdir = str(Path(__file__).resolve().parents[3] / 'out' / 'tmp')  # AGENTS.md rule 9, whatever TEMP says
os.makedirs(tempfile.tempdir, exist_ok=True)

try:
    import lupa
    try:
        from lupa import luajit21 as lua_module
    except ImportError:
        lua_module = lupa
except ImportError:
    lua_module = None

HERE = Path(mcp_tools.__file__).resolve().parent


class List(unittest.TestCase):
    def test_tools_are_well_formed(self):
        tools = mcp_tools.tools()
        names = [tool.name for tool in tools]
        self.assertEqual(len(names), len(set(names)))
        self.assertTrue(all(name.startswith("gmod_") for name in names))
        for tool in tools:
            with self.subTest(tool=tool.name):
                listing = tool.listing()
                self.assertEqual(listing["inputSchema"]["type"], "object")
                self.assertIs(listing["inputSchema"]["additionalProperties"], False)
                self.assertLess(len(tool.description), 900)
                self.assertTrue(callable(tool.handler))
                json.dumps(listing)
                for name in listing["inputSchema"].get("required", []):
                    self.assertIn(name, listing["inputSchema"]["properties"])
        self.assertLess(len(json.dumps([tool.listing() for tool in tools])), 30000)

    def test_every_session_tool_takes_a_session(self):
        for tool in mcp_tools.tools():
            if tool.name not in ("gmod_copies", "gmod_start", "gmod_attach"):
                self.assertIn("session", tool.schema["properties"], tool.name)


class Chat(unittest.TestCase):
    def test_chat_text_is_one_console_line(self):
        self.assertEqual(mcp_tools.chat_text('hi "there";\nquit'), "hi 'there', quit")
        self.assertEqual(len(mcp_tools.chat_text("x" * 500)), 200)
        self.assertEqual(mcp_tools.chat_text(None), "")


class FakeSession:
    def __init__(self, mode="client", root=None):
        self.mode, self.id, self.root = mode, "s1", root or Path(".")
        self.sent, self.lock = [], __import__("threading").RLock()
        self.live = (root or Path(".")) / "garrysmod" / "addons" / "gmod_mcp_live"

    def strict(self):
        return self.mode != "singleplayer"

    def running(self):
        return True

    def ended(self):
        return False

    def send(self, commands):
        self.sent += commands
        return [True] * len(commands)

    def log_size(self):
        return 0

    def log_text(self, offset=0):
        return "Can't use cheat command noclip in multiplayer, unless the server has sv_cheats set to 1.\n"

    def maps_loaded(self):
        return 1

    def lua(self, realm, code, timeout=20, bridge=False):
        self.last_lua = (realm, code)
        return {"ok": True, "values": ["done"], "value": "done", "route": "test"}

    def call(self, realm, function, argument=None, timeout=20):
        self.last_call = (realm, function, argument)
        return {"ok": True, "value": {"player": {"index": 1}}}


class Manager:
    def __init__(self, session):
        self.session = session

    def get(self, sid):
        return self.session


class Context:
    def __init__(self, session):
        self.manager = Manager(session)

    def progress(self, message):
        pass


def call(name, session, arguments):
    tool = next(tool for tool in mcp_tools.tools() if tool.name == name)
    return mcp_tools.run(tool, Context(session), arguments)


def body(result):
    return json.loads(result["content"][-1]["text"])


class Multiplayer(unittest.TestCase):
    def test_chat_goes_out_on_another_server(self):
        session = FakeSession("client")
        result = call("gmod_console", session, {"commands": ["say hello everyone"], "wait_seconds": 0})
        self.assertFalse(result["isError"])
        self.assertEqual(session.sent, ["say hello everyone"])
        said = body(call("gmod_player", session, {"action": "say", "text": 'hi; "all"'}))
        self.assertEqual((said["route"], said["said"]), ("console say", "hi, 'all'"))
        self.assertEqual(session.sent[-1], "say \"hi, 'all'\"")
        self.assertTrue(call("gmod_player", session, {"action": "say", "text": "  "})["isError"])

    def test_chat_lines_are_paced(self):
        for mode in ("client", "listen_host"):
            session = FakeSession(mode)
            with mock.patch("mcp_tools.time.sleep") as sleep:
                call("gmod_player", session, {"action": "say", "text": "one"})
                self.assertFalse(sleep.called)                  # nothing said before: no wait
                call("gmod_player", session, {"action": "say", "text": "two"})
            self.assertGreater(sleep.call_args[0][0], 0.5, mode)  # the second line waits out the interval

    def test_chat_on_a_hosted_server_goes_through_the_bridge(self):
        session = FakeSession("listen_host")
        result = call("gmod_player", session, {"action": "say", "text": "hello"})
        self.assertFalse(result["isError"])
        self.assertEqual(session.last_call[:2], ("server", "Player"))
        self.assertEqual(session.last_call[2]["action"], "say")

    def test_chat_in_single_player_is_fine(self):
        session = FakeSession("singleplayer")
        result = call("gmod_console", session, {"commands": ["say hi"], "wait_seconds": 0})
        self.assertFalse(result["isError"])
        self.assertEqual(session.sent, ["say hi"])

    def test_cheat_refusal_says_who_can_open_it(self):
        for mode, can in (("client", False), ("listen_host", True)):
            session = FakeSession(mode)
            answer = body(call("gmod_console", session, {"commands": ["noclip"], "wait_seconds": 0}))
            refusal = answer["refusals"][0]
            self.assertEqual((refusal["refusal"], refusal["gate"], refusal["you_can_change_it"]),
                             ("needs_sv_cheats", "sv_cheats", can))

    def test_server_actions_are_refused_on_another_server(self):
        for tool, arguments in (("gmod_npc", {"action": "spawn"}), ("gmod_spawn", {"kind": "prop"}),
                                ("gmod_world", {}), ("gmod_entity", {"target": 1}),
                                ("gmod_player", {"action": "teleport", "pos": [0, 0, 0]})):
            with self.subTest(tool=tool):
                result = call(tool, FakeSession("client"), arguments)
                self.assertTrue(result["isError"])
                self.assertIn("hosts", body(result)["error"])

    def test_the_players_own_keys_on_another_server(self):
        session = FakeSession("client")
        answer = body(call("gmod_player", session, {"action": "move", "forward": 1, "side": -1, "run": True,
                                                      "seconds": 0.05}))
        self.assertEqual(answer["route"], "console keys")
        self.assertEqual(session.sent, ["+forward", "+moveleft", "+speed", "-speed", "-moveleft", "-forward"])
        session.sent = []
        body(call("gmod_player", session, {"action": "press", "buttons": ["jump", "attack"], "seconds": 0.05}))
        self.assertEqual(session.sent, ["+jump", "+attack", "-attack", "-jump"])

    def test_sv_cheats_is_the_servers(self):
        result = body(call("gmod_convar", FakeSession("client"), {"action": "set", "name": "sv_cheats", "value": 1}))
        self.assertEqual((result["ok"], result["you_can_change_it"]), (False, False))

    def test_bad_values(self):
        result = call("gmod_convar", FakeSession("client"), {"action": "set", "name": "x", "value": 'a";quit'})
        self.assertTrue(result["isError"])


class LiveAddon(unittest.TestCase):
    def test_paths(self):
        with tempfile.TemporaryDirectory() as folder:
            session = FakeSession("singleplayer", Path(folder))
            good = call("gmod_addon", session, {"action": "write", "path": "autorun/server/greet.lua", "content": "x=1"})
            self.assertFalse(good["isError"], good)
            self.assertTrue((session.live / "lua" / "autorun" / "server" / "greet.lua").is_file())
            self.assertEqual(list(body(good)["reloaded"]), ["server"])   # an autorun file runs in its realm at once
            plain = body(call("gmod_addon", session, {"action": "write", "path": "lib/util.lua", "content": "y=1"}))
            self.assertNotIn("reloaded", plain)                           # a file never run is only written
            call("gmod_addon", session, {"action": "run", "path": "lib/util.lua", "realm": "client"})
            again = body(call("gmod_addon", session, {"action": "write", "path": "lib/util.lua", "content": "y=2"}))
            self.assertEqual(list(again["reloaded"]), ["client"])         # it ran in the client realm: again there
            quiet = body(call("gmod_addon", session, {"action": "write", "path": "lib/util.lua", "content": "y=3",
                                                      "reload": False}))
            self.assertNotIn("reloaded", quiet)
            self.assertEqual(body(call("gmod_addon", session, {"action": "list"}))["files"],
                             ["autorun/server/greet.lua", "lib/util.lua"])
            run = body(call("gmod_addon", session, {"action": "run", "path": "autorun/server/greet.lua"}))
            self.assertEqual(run["value"], "done")
            self.assertEqual(session.last_lua[0], "server")
            self.assertIn('include("autorun/server/greet.lua")', session.last_lua[1])
            for bad in ("../x.lua", "x.txt", "a/../../b.lua", "C:/x.lua", "x.lua\nprint(1)"):
                self.assertTrue(call("gmod_addon", session, {"action": "write", "path": bad, "content": ""})["isError"], bad)


class Results(unittest.TestCase):
    def test_errors_and_caps(self):
        def boom(ctx, args):
            raise mcp_tools.ToolError("nope", {"gate": "g"})
        tool = proto.Tool("t", "d", proto.schema({}), boom)
        result = mcp_tools.run(tool, None, {})
        self.assertTrue(result["isError"])
        self.assertEqual(json.loads(result["content"][0]["text"]), {"error": "nope", "gate": "g"})
        long = mcp_tools._cap("x" * (mcp_tools.TEXT_LIMIT + 10))
        self.assertTrue(long.endswith("narrow the request)"))

    def test_invalid_arguments(self):
        result = call("gmod_lua", FakeSession(), {"realm": "shared", "code": "x"})
        self.assertTrue(result["isError"])
        self.assertIn("is not one of", result["content"][0]["text"])


class FieldAndAttachTools(unittest.TestCase):
    def test_field_start_and_attach_refuse_without_allow_field(self):
        with tempfile.TemporaryDirectory() as folder:
            library = Path(folder) / "steamapps"
            root = library / "common" / "GarrysMod"
            (root / "garrysmod").mkdir(parents=True)
            (root / "gmod_win64.exe").write_bytes(b"MZ")
            (library / "appmanifest_4000.acf").write_text('"AppState"\n{\n\t"installdir"\t\t"GarrysMod"\n}\n',
                                                         encoding="utf-8")
            manager = mock.Mock()
            manager.main = Path(folder)
            ctx = mock.Mock(manager=manager)
            start_tool = next(t for t in mcp_tools.tools() if t.name == "gmod_start")
            attach_tool = next(t for t in mcp_tools.tools() if t.name == "gmod_attach")
            r1 = mcp_tools.run(start_tool, ctx, {"root": str(root)})
            r2 = mcp_tools.run(attach_tool, ctx, {"root": str(root)})
            self.assertTrue(r1["isError"])
            self.assertTrue(r2["isError"])
            self.assertIn("allow_field", body(r1)["error"])
            self.assertIn("allow_field", body(r2)["error"])

    def test_console_read_notes_missing_condebug(self):
        session = FakeSession("singleplayer")
        session.condebug = False
        session.log_text = lambda offset=0: ""
        answer = body(call("gmod_console_read", session, {}))
        self.assertFalse(answer["condebug"])
        self.assertIn("-condebug", answer["note"])

    def test_addon_refused_when_live_not_mounted(self):
        session = FakeSession("singleplayer")
        session.live_mounted = False
        result = call("gmod_addon", session, {"action": "list"})
        self.assertTrue(result["isError"])
        self.assertIn("gmod_start", body(result)["error"])

    def test_detach_tool_leaves_game_running(self):
        session = FakeSession("singleplayer")
        session.evidence = Path("out/ev")
        session.detach = lambda restore=True, reason="": {
            "record": {"detached": True, "game_left_running": True},
            "cleanup": {"removed": ["garrysmod/data/gmod_mcp"], "failed": []},
            "game_left_running": True}
        manager = Manager(session)
        manager.poc_lock = mock.Mock(held=False)
        manager.release_if_idle = mock.Mock()
        ctx = mock.Mock(manager=manager)
        tool = next(t for t in mcp_tools.tools() if t.name == "gmod_detach")
        answer = body(mcp_tools.run(tool, ctx, {}))
        self.assertTrue(answer["detached"])
        self.assertTrue(answer["game_left_running"])
        self.assertTrue(answer["lock_released"])

    def test_bridge_unload_and_luajit_keywords(self):
        import re
        for name in ("bridge_sv.lua", "bridge_cl.lua"):
            source = (HERE / name).read_text(encoding="utf-8")
            self.assertIn("function M.Unload()", source, name)
            self.assertIsNone(re.search(r"\.goto\b|\bgoto\s*=|\bcontinue\b", source), name)


@unittest.skipIf(lua_module is None, "lupa is not installed")
class Bridges(unittest.TestCase):
    def test_bridges_compile(self):
        runtime = lua_module.LuaRuntime()
        load = runtime.eval("function(source, name) local f, e = (loadstring or load)(source, name) return f ~= nil, e end")
        for name in ("bridge_sv.lua", "bridge_cl.lua"):
            ok, error = load((HERE / name).read_text(encoding="utf-8"), name)
            self.assertTrue(ok, error)

    def test_no_names_luajit_reserves(self):
        # GMod's Lua is LuaJIT: goto is reserved (a field needs ["goto"]), and "continue" is a GMod keyword.
        import re
        for name in ("bridge_sv.lua", "bridge_cl.lua"):
            source = (HERE / name).read_text(encoding="utf-8")
            self.assertIsNone(re.search(r"\.goto\b|\bgoto\s*=|\bcontinue\b", source), name)


if __name__ == "__main__":
    unittest.main()
