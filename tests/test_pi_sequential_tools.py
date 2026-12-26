#!/usr/bin/env python3
"""Runs the real `pi` against a fake local model: calls after a changing tool must see its result."""
import http.server
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import threading
import unittest

EXTENSIONS = Path(__file__).parents[1] / "dotfiles/pi/extensions"


def run_batch(calls, extensions):
    """Let the model send `calls` in one message; return the tool results Pi sends back, in order."""
    requests = []

    class Model(http.server.BaseHTTPRequestHandler):
        def log_message(self, *_):
            pass

        def do_POST(self):
            requests.append(json.loads(self.rfile.read(int(self.headers["Content-Length"]))))
            if len(requests) == 1:
                delta = {"tool_calls": [
                    {"index": i, "id": f"call_{i}", "type": "function",
                     "function": {"name": name, "arguments": json.dumps(args)}}
                    for i, (name, args) in enumerate(calls)]}
                reason = "tool_calls"
            else:
                delta, reason = {"content": "done"}, "stop"
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.end_headers()
            for choice in ({"delta": {"role": "assistant", **delta}, "finish_reason": None},
                           {"delta": {}, "finish_reason": reason}):
                chunk = {"id": "x", "object": "chat.completion.chunk", "created": 0, "model": "fake",
                         "choices": [{"index": 0, **choice}]}
                self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            self.wfile.write(b"data: [DONE]\n\n")

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Model)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    try:
        with tempfile.TemporaryDirectory() as tmp:
            agent, work = Path(tmp, "agent"), Path(tmp, "work")
            agent.mkdir()
            work.mkdir()
            (work / "f.txt").write_text("OLD\n")
            (agent / "models.json").write_text(json.dumps({"providers": {"fake": {
                "baseUrl": f"http://127.0.0.1:{server.server_port}/v1", "apiKey": "x",
                "api": "openai-completions", "models": [{"id": "fake"}]}}}))
            args = ["pi", "--no-extensions", "--no-session", "--model", "fake/fake"]
            for name in extensions:
                args += ["-e", str(EXTENSIONS / name)]
            result = subprocess.run(
                [*args, "-p", "go"], cwd=work, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=60,
                env={**os.environ, "PI_CODING_AGENT_DIR": str(agent), "PI_OFFLINE": "1"})
    finally:
        server.shutdown()
        server.server_close()
    if len(requests) < 2:
        raise AssertionError(f"pi sent no tool results:\n{result.stdout}\n{result.stderr}")
    return [str(m["content"]) for m in requests[1]["messages"] if m["role"] == "tool"]


READ = ("read", {"path": "f.txt"})
SLOW_WRITE = "sleep 0.5; echo NEW > f.txt"


@unittest.skipUnless(shutil.which("pi"), "pi is not installed")
class SequentialTools(unittest.TestCase):
    def test_pi_still_needs_the_workaround(self):
        # Fails once pi#11950 is fixed: then remove the sequential-tools extension.
        self.assertIn("OLD", run_batch([("bash", {"command": SLOW_WRITE}), READ], [])[1])

    def test_read_waits_for_bash(self):
        self.assertIn("NEW", run_batch([("bash", {"command": SLOW_WRITE}), READ], ["sequential-tools"])[1])

    def test_read_waits_for_cmd(self):
        call = ("cmd", {"command": "sh", "args": ["-c", SLOW_WRITE], "timeout": 10})
        self.assertIn("NEW", run_batch([call, READ], ["cmd"])[1])

    def test_bash_sees_write_and_edit(self):
        results = run_batch([
            ("write", {"path": "f.txt", "content": "one\n"}),
            ("bash", {"command": "cat f.txt"}),
            ("edit", {"path": "f.txt", "edits": [{"oldText": "one", "newText": "two"}]}),
            ("bash", {"command": "cat f.txt"}),
        ], ["sequential-tools"])
        self.assertIn("one", results[1])
        self.assertIn("two", results[3])


if __name__ == "__main__":
    unittest.main()
