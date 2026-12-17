#!/usr/bin/env python3
"""Unit tests for the headless AGUI v0.4 backend contract runner (test_agui_service.py)."""

from __future__ import annotations

import hashlib
import json
import sys
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

import test_agui_service as runner_mod  # noqa: E402


class _MockAGUIServerHandler(BaseHTTPRequestHandler):
    poll_count = 0

    def log_message(self, format: str, *args) -> None:  # noqa: A002
        return

    def _send_json_etag(self, obj: dict) -> None:
        raw = json.dumps(obj, sort_keys=True).encode("utf-8")
        etag = f'"{hashlib.sha256(raw).hexdigest()[:12]}"'
        if self.headers.get("If-None-Match") == etag:
            self.send_response(304)
            self.send_header("ETag", etag)
            self.end_headers()
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("ETag", etag)
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def do_GET(self) -> None:
        base = f"http://{self.headers.get('Host')}"
        if self.path == "/app":
            self._send_json_etag({
                "schemaVersion": "0.4",
                "id": "contract-test-app",
                "title": "Contract Test",
                "imports": [
                    {"id": "theme", "kind": "styles", "url": f"{base}/blocks/theme.json", "version": "1"}
                ],
                "prefetch": [
                    {"id": "done-screen", "kind": "screen", "url": f"{base}/blocks/done-screen.json", "version": "1"}
                ],
                "state": {"status": "idle"},
                "root": {
                    "type": "vstack",
                    "style": "card",
                    "children": [
                        {"type": "text", "text": "Status: {{status}}"},
                        {
                            "type": "button",
                            "label": "Start",
                            "action": {"type": "callback", "event": "job.start", "endpoint": f"{base}/callbacks/start"},
                        },
                    ],
                },
            })
        elif self.path == "/blocks/theme.json":
            self._send_json_etag({
                "kind": "styles",
                "id": "theme",
                "version": "1",
                "styles": {"card": {"cornerRadius": 12, "padding": 16}},
            })
        elif self.path == "/blocks/done-screen.json":
            self._send_json_etag({
                "kind": "screen",
                "id": "done-screen",
                "version": "1",
                "screen": {"title": "Done", "root": {"type": "text", "text": "All done!"}},
            })
        else:
            self.send_response(404)
            self.end_headers()

    def do_POST(self) -> None:
        length = int(self.headers.get("Content-Length", "0"))
        body = json.loads(self.rfile.read(length).decode("utf-8")) if length else {}
        base = f"http://{self.headers.get('Host')}"
        cached = self.headers.get("X-AGUI-Cached-Blocks", "")
        if self.path == "/callbacks/start":
            _MockAGUIServerHandler.poll_count = 0
            resp = {
                "aguiResponse": "0.4",
                "state": {"status": "running", "jobId": "job-42", "sawCachedTheme": "theme@1" in cached},
                "refresh": {"interval": 2, "endpoint": f"{base}/callbacks/poll", "method": "POST", "event": "job.poll"},
            }
        elif self.path == "/callbacks/poll":
            _MockAGUIServerHandler.poll_count += 1
            if _MockAGUIServerHandler.poll_count == 1:
                resp = {"aguiResponse": "0.4", "state": {"status": "working", "step": 1, "echoJob": body.get("payload", {}).get("jobId")}}
            else:
                resp = {
                    "aguiResponse": "0.4",
                    "state": {"status": "done", "step": 2},
                    "refresh": None,
                    "actions": [{"type": "toast", "message": "Completed", "style": "success"}],
                }
        else:
            self.send_response(404)
            self.end_headers()
            return
        raw = json.dumps(resp).encode("utf-8")
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)


class TestAGUIServiceRunnerTests(unittest.TestCase):
    def test_end_to_end_boot_blocks_etag_and_callback_journey(self) -> None:
        server = ThreadingHTTPServer(("127.0.0.1", 0), _MockAGUIServerHandler)
        port = server.server_address[1]
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()

        journey = {
            "bootPath": "/app",
            "steps": [
                {
                    "name": "start-job",
                    "path": "/callbacks/start",
                    "callback": {"event": "job.start", "payload": {}},
                    "save": {"jobId": "state.jobId"},
                    "assertEquals": {"state.status": "running", "state.sawCachedTheme": True},
                    "assertPresent": ["refresh.interval"],
                },
                {
                    "name": "poll-1",
                    "path": "/callbacks/poll",
                    "callback": {"event": "job.poll", "payload": {"jobId": "{{saved.jobId}}"}},
                    "assertEquals": {"state.step": 1, "state.echoJob": "job-42"},
                    "assertAbsent": ["refresh"],
                },
                {
                    "name": "poll-2-stops-refresh",
                    "path": "/callbacks/poll",
                    "callback": {"event": "job.poll", "payload": {"jobId": "{{saved.jobId}}"}},
                    "assertEquals": {"state.status": "done", "refresh": None},
                },
            ],
        }

        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as tmp:
            json.dump(journey, tmp)
            journey_path = tmp.name

        try:
            code = runner_mod.main(["--base-url", f"http://127.0.0.1:{port}", "--journey", journey_path])
            self.assertEqual(code, 0)
        finally:
            server.shutdown()
            server.server_close()
            Path(journey_path).unlink(missing_ok=True)


if __name__ == "__main__":
    unittest.main()
