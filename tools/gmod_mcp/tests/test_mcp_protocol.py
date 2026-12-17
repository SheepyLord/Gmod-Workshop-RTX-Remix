"""Tests of mcp_protocol.py: framing, message kinds, version handshake, the schema validator, tool listings."""
import json
import unittest

import mcp_protocol as proto


class Framing(unittest.TestCase):
    def test_one_object_and_a_batch(self):
        self.assertEqual(proto.decode(b'{"jsonrpc":"2.0","id":1,"method":"ping"}'),
                         [{"jsonrpc": "2.0", "id": 1, "method": "ping"}])
        self.assertEqual(len(proto.decode('[{"jsonrpc":"2.0","method":"a"},{"jsonrpc":"2.0","method":"b"}]')), 2)

    def test_parse_errors(self):
        for line, code in ((b"{nope", proto.PARSE_ERROR), (b"\xff\xfe", proto.PARSE_ERROR),
                           (b"42", proto.INVALID_REQUEST), (b"[]", proto.INVALID_REQUEST), (b"[1]", proto.INVALID_REQUEST)):
            with self.subTest(line=line):
                with self.assertRaises(proto.RpcError) as caught:
                    proto.decode(line)
                self.assertEqual(caught.exception.code, code)

    def test_encode_is_one_line(self):
        data = proto.encode({"jsonrpc": "2.0", "id": 1, "result": {"text": "a\nb\r\nc", "w": "é"}})
        self.assertTrue(data.endswith(b"\n"))
        self.assertEqual(data.count(b"\n"), 1)
        self.assertEqual(json.loads(data)["result"]["text"], "a\nb\r\nc")

    def test_encode_refuses_nan(self):
        with self.assertRaises(ValueError):
            proto.encode({"x": float("nan")})


class Kinds(unittest.TestCase):
    def test_kinds(self):
        cases = [({"jsonrpc": "2.0", "id": 1, "method": "x"}, "request"),
                 ({"jsonrpc": "2.0", "id": "a", "method": "x"}, "request"),
                 ({"jsonrpc": "2.0", "method": "x"}, "notification"),
                 ({"jsonrpc": "2.0", "id": 1, "result": {}}, "response"),
                 ({"jsonrpc": "2.0", "id": 1, "error": {}}, "response"),
                 ({"id": 1, "method": "x"}, "invalid"),
                 ({"jsonrpc": "2.0", "id": True, "method": "x"}, "invalid"),
                 ({"jsonrpc": "2.0", "id": 1.5, "method": "x"}, "invalid"),
                 ({"jsonrpc": "2.0", "id": 1, "method": 3}, "invalid"),
                 ({"jsonrpc": "2.0"}, "invalid")]
        for message, expected in cases:
            with self.subTest(message=message):
                self.assertEqual(proto.kind(message), expected)

    def test_negotiate(self):
        self.assertEqual(proto.negotiate("2025-06-18"), "2025-06-18")
        self.assertEqual(proto.negotiate("2024-11-05"), "2024-11-05")
        self.assertEqual(proto.negotiate("1999-01-01"), proto.SUPPORTED_VERSIONS[0])
        self.assertEqual(proto.negotiate(None), proto.SUPPORTED_VERSIONS[0])

    def test_error_shape(self):
        message = proto.error(7, proto.INVALID_PARAMS, "bad", {"x": 1})
        self.assertEqual(message, {"jsonrpc": "2.0", "id": 7, "error": {"code": -32602, "message": "bad", "data": {"x": 1}}})


class Validator(unittest.TestCase):
    schema = proto.schema({"name": {"type": "string", "minLength": 1, "maxLength": 5, "pattern": "^[a-z]+$"},
                           "count": {"type": "integer", "minimum": 1, "maximum": 3},
                           "ratio": {"type": "number"},
                           "mode": {"type": "string", "enum": ["a", "b"]},
                           "maybe": {"type": ["string", "null"]},
                           "list": {"type": "array", "items": {"type": "integer"}, "minItems": 1, "maxItems": 2},
                           "flag": {"type": "boolean"}}, ["name"])

    def check(self, value):
        return proto.validate(self.schema, value)

    def test_valid(self):
        self.assertEqual(self.check({"name": "ab", "count": 2, "ratio": 0.5, "mode": "a", "maybe": None,
                                     "list": [1], "flag": False}), [])

    def test_problems(self):
        cases = [({}, "'name' is required"), ({"name": "ab", "x": 1}, "unknown argument 'x'"),
                 ({"name": 3}, "expected string"), ({"name": "AB"}, "does not match"),
                 ({"name": "abcdef"}, "at most 5"), ({"name": ""}, "at least 1 character"),
                 ({"name": "a", "count": True}, "expected integer"), ({"name": "a", "count": 9}, "at most 3"),
                 ({"name": "a", "count": 0}, "at least 1"), ({"name": "a", "mode": "c"}, "is not one of"),
                 ({"name": "a", "list": []}, "at least 1 item"), ({"name": "a", "list": [1, 2, 3]}, "at most 2 item"),
                 ({"name": "a", "list": ["x"]}, "list[0]: expected integer"), ({"name": "a", "maybe": 1}, "string or null"),
                 ({"name": "a", "ratio": "1"}, "expected number"), ({"name": "a", "flag": 1}, "expected boolean")]
        for value, expected in cases:
            with self.subTest(value=value):
                problems = self.check(value)
                self.assertTrue(any(expected in problem for problem in problems), problems)

    def test_not_an_object(self):
        self.assertEqual(proto.validate(self.schema, []), ["arguments: expected object, got list"])


class Results(unittest.TestCase):
    def test_tool_result_and_contents(self):
        result = proto.tool_result([proto.text("t"), proto.image(b"\x89PNG", "image/png")], is_error=True,
                                   structured={"a": 1})
        self.assertEqual(result["content"][0], {"type": "text", "text": "t"})
        self.assertEqual(result["content"][1], {"type": "image", "data": "iVBORw==", "mimeType": "image/png"})
        self.assertIs(result["isError"], True)
        self.assertEqual(result["structuredContent"], {"a": 1})

    def test_listing(self):
        tool = proto.Tool("t_x", "does x", proto.schema({}), lambda ctx, args: None, "X", read_only=True)
        listing = tool.listing()
        self.assertEqual(listing["name"], "t_x")
        self.assertEqual(listing["inputSchema"], {"type": "object", "properties": {}, "additionalProperties": False})
        self.assertIs(listing["annotations"]["readOnlyHint"], True)
        self.assertEqual(listing["title"], "X")


if __name__ == "__main__":
    unittest.main()
