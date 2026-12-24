#!/usr/bin/env python3
import base64
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import unittest

HERE = os.path.dirname(os.path.realpath(__file__))
sys.dont_write_bytecode = True
sys.path.insert(0, HERE)
import timgram_mcp

SOURCES = os.path.join(HERE, "../../packages/AIAssistantUI/Sources/AIAssistantUI")
SWIFT = os.path.join(SOURCES, "TimgramAgentBridge.swift")
SENDING = os.path.join(SOURCES, "TimgramAgentMessage.swift")


class ServerTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.mkdtemp(dir="/tmp")
        self.addCleanup(shutil.rmtree, self.folder)
        self.path = os.path.join(self.folder, "s")

    def serve(self, answers):
        listener = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        listener.bind(self.path)
        listener.listen(4)
        self.requests = []

        def run():
            for answer in answers:
                client, _ = listener.accept()
                with client:
                    self.requests.append(json.loads(client.makefile("rb").readline()))
                    client.sendall(json.dumps(answer).encode() + b"\n")
        threading.Thread(target=run, daemon=True).start()
        self.addCleanup(listener.close)

    def talk(self, *messages):
        text = "".join(json.dumps(dict({"jsonrpc": "2.0"}, **message)) + "\n" for message in messages)
        done = subprocess.run([sys.executable, os.path.join(HERE, "timgram_mcp.py")], input=text, capture_output=True, text=True, timeout=30,
                              env=dict(os.environ, TIMGRAM_AGENT_SOCKET=self.path))
        self.assertEqual(done.stderr, "")
        return [json.loads(line) for line in done.stdout.splitlines()]

    def test_handshake_and_tools(self):
        replies = self.talk({"id": 1, "method": "initialize", "params": {"protocolVersion": "2025-03-26"}}, {"method": "notifications/initialized"},
                            {"id": 2, "method": "tools/list"}, {"id": 3, "method": "nope"})
        self.assertEqual([reply["id"] for reply in replies], [1, 2, 3])
        self.assertEqual(replies[0]["result"]["protocolVersion"], "2025-03-26")
        listed = {tool["name"]: tool for tool in replies[1]["result"]["tools"]}
        self.assertEqual(set(listed), set(timgram_mcp.READ + timgram_mcp.WRITE))
        self.assertEqual(listed["read_messages"]["inputSchema"]["properties"]["chat"]["type"], "string")
        self.assertFalse(listed["send_message"]["annotations"]["readOnlyHint"])
        self.assertIn("error", replies[2])

    def test_call_reaches_the_app(self):
        self.serve([{"ok": True, "result": {"text": "Привет"}}, {"ok": False, "error": "The user declined this request."}])
        replies = self.talk({"id": 1, "method": "tools/call", "params": {"name": "read_messages", "arguments": {"chat": "me"}}},
                            {"id": 2, "method": "tools/call", "params": {"name": "send_message", "arguments": {"chat": "me", "text": "x"}}})
        self.assertEqual(self.requests[0], {"action": "read_messages", "params": {"chat": "me"}})
        self.assertIn("Привет", replies[0]["result"]["content"][0]["text"])
        self.assertTrue(replies[1]["result"]["isError"])
        self.assertIn("declined", replies[1]["result"]["content"][0]["text"])

    def test_closed_app_and_unknown_tool(self):
        replies = self.talk({"id": 1, "method": "tools/call", "params": {"name": "list_chats"}}, {"id": 2, "method": "tools/call", "params": {"name": "delete_chat"}})
        self.assertIn("Access for AI Agents", replies[0]["result"]["content"][0]["text"])
        self.assertIn("Unknown tool", replies[1]["result"]["content"][0]["text"])

    def test_media_name_stays_in_its_folder(self):
        saved = timgram_mcp.save_media({"name": "../../.evil/../x.png", "data": base64.b64encode(b"abc").decode()})
        self.addCleanup(shutil.rmtree, os.path.dirname(saved["path"]))
        self.assertEqual(os.path.basename(saved["path"]), "x.png")
        self.assertNotIn("data", saved)
        with open(saved["path"], "rb") as handle:
            self.assertEqual(handle.read(), b"abc")

    def test_lists_match_the_app(self):
        with open(SWIFT, encoding="utf-8") as handle:
            source = handle.read()
        for name, expected in (("readActions", timgram_mcp.READ), ("askActions", timgram_mcp.WRITE)):
            body = re.search(name + r": Set<String> = \[(.*?)\]", source, re.S).group(1)
            self.assertEqual(set(re.findall(r'"(\w+)"', body)), set(expected))

    def test_sending_parameters_match_the_app(self):
        with open(SENDING, encoding="utf-8") as handle:
            body = re.search(r"static let parameters: .*? = \[\n(.*?)\n    \]", handle.read(), re.S).group(1)
        app = {name: set(re.findall(r'"(\w+)"', names)) for name, names in re.findall(r'"(\w+)": \[(.*?)\]', body)}
        listed = {tool["name"]: tool["inputSchema"] for tool in timgram_mcp.tools() if tool["name"] in timgram_mcp.WRITE}
        self.assertEqual({name: set(schema["properties"]) for name, schema in listed.items()}, app)
        for name, schema in listed.items():
            self.assertLessEqual(set(schema["required"]), set(schema["properties"]), name)
            self.assertNotRegex(json.dumps(schema), r'"@\w+"', name)
            self.assertNotIn("VM", json.dumps(schema), name)

    def test_own_catalog_is_complete_without_dictator(self):
        for path in timgram_mcp.CATALOGS[:2]:
            with open(path, encoding="utf-8") as handle:
                catalog = json.load(handle)
            self.assertEqual({tool["name"] for tool in catalog["tools"]}, set(timgram_mcp.READ + timgram_mcp.WRITE))
        for tool in timgram_mcp.tools():
            self.assertNotRegex(json.dumps(tool["inputSchema"]), r'"@\w+"', tool["name"])

    def test_only_sending_is_offered(self):
        for name in timgram_mcp.WRITE:
            self.assertNotRegex(name, "delete|edit|remove|clear|join|leave|admin|manage|update")
        listed = {tool["name"]: tool for tool in timgram_mcp.tools()}
        self.assertFalse({"remove", "clear", "action"} & (set(listed["saved_stickers"]["inputSchema"]["properties"]) | set(listed["share_live_location"]["inputSchema"]["properties"])))
        self.assertTrue(all(tool["annotations"]["readOnlyHint"] == (name in timgram_mcp.READ) for name, tool in listed.items()))


if __name__ == "__main__":
    unittest.main()
