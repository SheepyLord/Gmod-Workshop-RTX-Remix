"""Tests of mcp_lua.py: routes per mode and realm, the console lines, and the request wrapper run in a real Lua
(lupa, LuaJIT when lupa has it) against stand-ins for GMod's functions."""
import json
import re
import unittest

import mcp_lua

try:
    import lupa
    try:
        from lupa import luajit21 as lua_module
    except ImportError:
        lua_module = lupa
except ImportError:
    lua_module = None

ID = "0123456789abcdef"
TOKEN = "feedfacefeedface"

STUBS = r'''
local rawtype = type
type = function(v)
    local mt = rawtype(v) == "table" and getmetatable(v) or nil
    if mt and mt.__gmodtype then return mt.__gmodtype end
    return rawtype(v)
end
CLIENT, SERVER = false, true
function SysTime() return 12.5 end
function isfunction(v) return rawtype(v) == "function" end
function istable(v) return rawtype(v) == "table" end
function IsValid(v) return v ~= nil and v.valid == true end
function Vector(x, y, z) return setmetatable({ x = x, y = y, z = z }, { __gmodtype = "Vector" }) end
function Entity(i)
    return setmetatable({ valid = i > 0, EntIndex = function() return i end, GetClass = function() return "prop_physics" end,
                          IsPlayer = function() return false end }, { __gmodtype = "Entity" })
end
function CompileString(code, name, handle)
    local fn, err = (loadstring or load)(code, "=" .. name)
    if fn then return fn end
    return err
end
'''


def lua_value(value):
    """A lupa table as Python data (what util.TableToJSON would encode)."""
    if lua_module is not None and lua_module.lua_type(value) == "table":
        items = dict(value.items())
        if items and all(isinstance(key, int) for key in items) and sorted(items) == list(range(1, len(items) + 1)):
            return [lua_value(items[key]) for key in sorted(items)]
        return {str(key): lua_value(item) for key, item in items.items()}
    return value


@unittest.skipIf(lua_module is None, "lupa is not installed")
class Wrapper(unittest.TestCase):
    def run_snippet(self, code, bridge=False, files=None):
        runtime = lua_module.LuaRuntime(unpack_returned_tuples=True)
        runtime.execute(STUBS)
        written = {}
        stored = dict(files or {})
        runtime.globals().util = runtime.table_from({"TableToJSON": lambda table: json.dumps(lua_value(table))})
        runtime.globals().file = runtime.table_from({
            "CreateDir": lambda path: None,
            "Write": lambda path, data: written.__setitem__(path, data),
            "Read": lambda path, where: stored.get(path)})
        runtime.globals().RunString = lambda source, name: runtime.execute(source)
        runtime.execute(mcp_lua.snippet(ID, TOKEN, code, bridge=bridge, realm="server"))
        self.assertEqual(list(written), [f"gmod_mcp/out/{ID}.json"])
        body = json.loads(written[f"gmod_mcp/out/{ID}.json"])
        self.assertEqual((body["id"], body["token"], body["realm"]), (ID, TOKEN, "server"))
        return body

    def test_values_with_a_hole_vectors_and_entities(self):
        body = self.run_snippet('return 1, nil, "x]]y", Vector(1, 2, 3), Entity(7), Entity(0), {a = {b = true}}')
        self.assertTrue(body["ok"])
        values = mcp_lua.decode_values(body)
        self.assertEqual(values, [1, None, "x]]y", [1, 2, 3], {"index": 7, "class": "prop_physics"}, "NULL",
                                  {"a": {"b": True}}])

    def test_runtime_error(self):
        body = self.run_snippet('error("boom")')
        self.assertFalse(body["ok"])
        self.assertIn("boom", body["error"])

    def test_syntax_error(self):
        body = self.run_snippet("return )")
        self.assertFalse(body["ok"])
        self.assertTrue(body["error"].startswith("syntax error"))

    def test_no_return_value(self):
        body = self.run_snippet("local x = 1")
        self.assertTrue(body["ok"])
        self.assertEqual(mcp_lua.decode_values(body), [])

    def test_cycles_and_nan(self):
        body = self.run_snippet("local t = {} t.self = t return t, 0/0")
        self.assertEqual(mcp_lua.decode_values(body), [{"self": "<cycle>"}, body["values"][1]])
        self.assertIn(str(body["values"][1]).lower().lstrip("-"), ("nan", "-nan", "nan(ind)"))

    def test_bridge_missing(self):
        body = self.run_snippet("return 1", bridge=True)
        self.assertFalse(body["ok"])
        self.assertIn("bridge file is missing", body["error"])

    def test_bridge_loaded_from_the_data_file(self):
        bridge = "GMODMCP = { VERSION = %d, REALM = 'server', Ping = function() return 'pong' end }" % mcp_lua.BRIDGE_VERSION
        body = self.run_snippet("return GMODMCP.Ping()", bridge=True, files={"gmod_mcp/bridge_sv.txt": bridge})
        self.assertEqual(mcp_lua.decode_values(body), ["pong"])


class Lines(unittest.TestCase):
    def test_long_string_cannot_end_early(self):
        for code in ("a", "]]", "x]=]y]]", "]==]"):
            literal = mcp_lua.long_string(code)
            level = re.match(r"\[(=*)\[", literal).group(1)
            self.assertNotIn("]" + level + "]", code)
            self.assertTrue(literal.endswith("]" + level + "]"))

    def test_runner_avoids_console_pitfalls(self):
        runner = mcp_lua.runner(ID)
        for route in ("lua_run", "lua_run_cl", "sendlua"):
            line = mcp_lua.console_line(route, ID)
            self.assertNotIn(";", line)
            self.assertNotIn("//", line)
            self.assertLess(len(line), 512)
        payload = re.search(r"SendLua\(\[\[(.*)\]\]\)", mcp_lua.console_line("sendlua", ID)).group(1)
        self.assertEqual(payload, runner)
        self.assertLess(len(payload.encode()), 254)

    def test_ids_and_tokens_are_checked(self):
        for bad in ("../x", "0123", "0123456789ABCDEF", "0123456789abcdeg"):
            with self.assertRaises(ValueError):
                mcp_lua.runner(bad)
        with self.assertRaises(ValueError):
            mcp_lua.snippet(ID, "not-hex", "return 1")
        with self.assertRaises(ValueError):
            mcp_lua.snippet(ID, TOKEN, "return 1", realm="menu")
        with self.assertRaises(ValueError):
            mcp_lua.console_line("rcon", ID)


class Routes(unittest.TestCase):
    def test_matrix(self):
        expect = {
            ("singleplayer", "server", True): "lua_run", ("listen_host", "server", False): "lua_run",
            ("singleplayer", "client", None): "sendlua", ("listen_host", "client", None): "sendlua",
            ("client", "client", None): "lua_run_cl", ("singleplayer", "menu", True): "rtxdebug",
            ("client", "server", None): None, ("menu", "server", None): None, ("menu", "client", None): None,
            ("singleplayer", "menu", False): None, ("listen_host", "menu", None): None,
            ("singleplayer", "shared", None): None}
        for (mode, realm, gate), route in expect.items():
            with self.subTest(mode=mode, realm=realm, gate=gate):
                found, why = mcp_lua.route_for(mode, realm, gate)
                self.assertEqual(found, route)
                self.assertEqual(why is None, route is not None)

    def test_refusals_say_why(self):
        self.assertIn("operator", mcp_lua.route_for("client", "server", None)[1])
        self.assertIn("developer gate", mcp_lua.route_for("singleplayer", "menu", False)[1])
        self.assertIn("closed", mcp_lua.route_for("singleplayer", "menu", False)[1])


class Results(unittest.TestCase):
    def test_decode_values(self):
        self.assertEqual(mcp_lua.decode_values({"n": 3, "values": [1, 2]}), [1, 2, None])
        self.assertEqual(mcp_lua.decode_values({"n": 3, "values": {"1": "a", "3": "c", "x": 0}}), ["a", None, "c"])
        self.assertEqual(mcp_lua.decode_values({"n": 0}), [])

    def test_read_result(self):
        import tempfile
        from pathlib import Path
        scratch = Path(__file__).resolve().parents[3] / 'out' / 'tmp'  # AGENTS.md rule 9, whatever TEMP says
        scratch.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=scratch) as folder:
            path = Path(folder) / "r.json"
            self.assertIsNone(mcp_lua.read_result(path, ID, TOKEN))
            path.write_text("{partial", encoding="utf-8")
            self.assertIsNone(mcp_lua.read_result(path, ID, TOKEN))
            path.write_text(json.dumps({"id": ID, "token": "other"}), encoding="utf-8")
            with self.assertRaises(RuntimeError):
                mcp_lua.read_result(path, ID, TOKEN)
            path.write_text(json.dumps({"id": ID, "token": TOKEN, "ok": True}), encoding="utf-8")
            self.assertTrue(mcp_lua.read_result(path, ID, TOKEN)["ok"])


if __name__ == "__main__":
    unittest.main()
