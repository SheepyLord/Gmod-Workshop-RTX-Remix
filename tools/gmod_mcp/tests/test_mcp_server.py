"""Tests of mcp_server.py's JSON-RPC loop with stand-in tools: no game, no session manager."""
import io
import json
import threading
import time
import unittest

import mcp_protocol as proto
import mcp_server


class Output(io.BytesIO):
    def __init__(self):
        super().__init__()
        self.lock = threading.Lock()

    def messages(self):
        with self.lock:
            return [json.loads(line) for line in self.getvalue().splitlines() if line.strip()]


def make_server(tools):
    output = Output()
    server = mcp_server.Server(output, manager=object(), tools={tool.name: tool for tool in tools})
    return server, output


def wait_for(output, predicate, seconds=5.0):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        found = [message for message in output.messages() if predicate(message)]
        if found:
            return found[0]
        time.sleep(0.01)
    raise AssertionError("no such message: " + repr(output.messages()))


class Loop(unittest.TestCase):
    def setUp(self):
        self.release = threading.Event()
        self.seen = []

        def echo(ctx, args):
            self.seen.append(args)
            ctx.progress("working")
            return {"echo": args.get("word")}

        def slow(ctx, args):
            self.release.wait(5)
            return "late"

        def image(ctx, args):
            return proto.tool_result([proto.image(b"abc", "image/jpeg"), proto.text("shot")])

        self.server, self.output = make_server([
            proto.Tool("echo", "echoes", proto.schema({"word": {"type": "string"}}, ["word"]), echo),
            proto.Tool("slow", "waits", proto.schema({}), slow),
            proto.Tool("image", "an image", proto.schema({}), image)])

    def tearDown(self):
        self.release.set()
        self.server.pool.shutdown(wait=True)

    def send(self, message):
        self.server.handle_line(proto.encode(message))

    def test_initialize(self):
        self.send({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-03-26"}})
        answer = wait_for(self.output, lambda m: m.get("id") == 1)
        self.assertEqual(answer["result"]["protocolVersion"], "2025-03-26")
        self.assertEqual(answer["result"]["capabilities"], {"tools": {"listChanged": False}})
        self.assertEqual(answer["result"]["serverInfo"]["name"], "gmod-mcp")
        self.assertIn("gmod_start", answer["result"]["instructions"])

    def test_ping_and_unknown_method(self):
        self.send({"jsonrpc": "2.0", "id": "p", "method": "ping"})
        self.assertEqual(wait_for(self.output, lambda m: m.get("id") == "p")["result"], {})
        self.send({"jsonrpc": "2.0", "id": 2, "method": "resources/list"})
        self.assertEqual(wait_for(self.output, lambda m: m.get("id") == 2)["error"]["code"], proto.METHOD_NOT_FOUND)

    def test_notifications_get_no_answer(self):
        self.send({"jsonrpc": "2.0", "method": "notifications/initialized"})
        self.send({"jsonrpc": "2.0", "method": "notifications/whatever"})
        time.sleep(0.1)
        self.assertEqual(self.output.messages(), [])
        self.assertTrue(self.server.initialized)

    def test_parse_error_has_null_id(self):
        self.server.handle_line(b"{not json\n")
        answer = wait_for(self.output, lambda m: "error" in m)
        self.assertIsNone(answer["id"])
        self.assertEqual(answer["error"]["code"], proto.PARSE_ERROR)

    def test_invalid_message(self):
        self.send({"id": 4, "method": "ping"})
        self.assertEqual(wait_for(self.output, lambda m: m.get("id") == 4)["error"]["code"], proto.INVALID_REQUEST)

    def test_tools_list(self):
        self.send({"jsonrpc": "2.0", "id": 3, "method": "tools/list"})
        tools = wait_for(self.output, lambda m: m.get("id") == 3)["result"]["tools"]
        self.assertEqual([tool["name"] for tool in tools], ["echo", "slow", "image"])

    def test_call_with_progress(self):
        self.send({"jsonrpc": "2.0", "id": 5, "method": "tools/call",
                   "params": {"name": "echo", "arguments": {"word": "hi"}, "_meta": {"progressToken": "tok"}}})
        answer = wait_for(self.output, lambda m: m.get("id") == 5)
        self.assertFalse(answer["result"]["isError"])
        self.assertEqual(json.loads(answer["result"]["content"][0]["text"]), {"echo": "hi"})
        progress = wait_for(self.output, lambda m: m.get("method") == "notifications/progress")
        self.assertEqual(progress["params"]["progressToken"], "tok")

    def test_invalid_arguments_are_a_tool_error(self):
        self.send({"jsonrpc": "2.0", "id": 6, "method": "tools/call", "params": {"name": "echo", "arguments": {"w": 1}}})
        answer = wait_for(self.output, lambda m: m.get("id") == 6)
        self.assertTrue(answer["result"]["isError"])
        self.assertIn("'word' is required", answer["result"]["content"][0]["text"])
        self.assertEqual(self.seen, [])

    def test_unknown_tool_is_a_protocol_error(self):
        self.send({"jsonrpc": "2.0", "id": 7, "method": "tools/call", "params": {"name": "nope", "arguments": {}}})
        self.assertEqual(wait_for(self.output, lambda m: m.get("id") == 7)["error"]["code"], proto.INVALID_PARAMS)

    def test_image_result_passes_through(self):
        self.send({"jsonrpc": "2.0", "id": 8, "method": "tools/call", "params": {"name": "image", "arguments": {}}})
        content = wait_for(self.output, lambda m: m.get("id") == 8)["result"]["content"]
        self.assertEqual(content[0]["type"], "image")
        self.assertEqual(content[0]["mimeType"], "image/jpeg")

    def test_calls_run_concurrently_and_cancel_suppresses_the_answer(self):
        self.send({"jsonrpc": "2.0", "id": 9, "method": "tools/call", "params": {"name": "slow", "arguments": {}}})
        self.send({"jsonrpc": "2.0", "id": 10, "method": "ping"})
        wait_for(self.output, lambda m: m.get("id") == 10)  # answered while the slow call waits
        self.send({"jsonrpc": "2.0", "method": "notifications/cancelled", "params": {"requestId": 9}})
        self.release.set()
        time.sleep(0.3)
        self.assertFalse(any(m.get("id") == 9 for m in self.output.messages()))


if __name__ == "__main__":
    unittest.main()
