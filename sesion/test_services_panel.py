from contextlib import ExitStack
import json
from pathlib import Path
import sys
import tempfile
from threading import Thread
import unittest

import cycle
import pickers
import services_panel


class SessionServices(unittest.TestCase):
    def setUp(self):
        stack = ExitStack()
        self.addCleanup(stack.close)
        self.root = Path(stack.enter_context(tempfile.TemporaryDirectory()))
        self.prefs = self.root / "private" / "session-services.json"
        self.env = {"HOME": str(self.root), "XDG_RUNTIME_DIR": str(self.root),
                    "MNTG_SERVICE_PREFS": str(self.prefs)}
        self.catalog = {"gestures": [sys.executable, "-c", "import time; time.sleep(60)"]}
        self.controls = services_panel.Controller(self.env, cycle.child, self.catalog)
        stack.callback(self.controls.close)
        self.sock = stack.enter_context(services_panel.server(self.env))

    def request(self, action, **fields):
        worker = Thread(target=services_panel.serve_one, args=(self.sock, self.controls))
        worker.start()
        request = {"kind": "session-services", "action": action, **fields}
        try:
            reply = pickers.respond(json.dumps(request), self.env)
            self.assertTrue(reply["ok"])
            return reply["data"]
        finally:
            worker.join(1)
            self.assertFalse(worker.is_alive())

    def gesture(self, data):
        return next(row for row in data["entries"] if row["id"] == "gestures")

    def test_start_stop_and_reject_outside_catalog(self):
        self.assertFalse(self.gesture(self.request("list"))["running"])
        self.assertTrue(self.gesture(self.request("start", id="gestures"))["running"])
        proc = self.controls.children["gestures"][0]
        self.request("start", id="gestures")
        self.assertIs(proc, self.controls.children["gestures"][0])
        for key in ("polkit", "keyd", "hyprmoncfgd", ["/usr/bin/true"]):
            self.assertTrue(self.request("start", id=key)["error"])
        self.assertFalse(self.gesture(self.request("stop", id="gestures"))["running"])
        self.assertIsNotNone(proc.poll())

    def test_preferences_persist_and_only_affect_boot(self):
        self.controls.boot()
        response = self.request("autostart", id="gestures", enabled=False)
        self.assertFalse(self.gesture(response)["autostart"])
        self.assertTrue(self.gesture(response)["running"])
        self.assertEqual(self.prefs.stat().st_mode & 0o777, 0o600)

        self.controls.close()
        with ExitStack() as cleanup:
            other = services_panel.Controller(self.env, cycle.child, self.catalog)
            cleanup.callback(other.close)
            other.boot()
            self.assertFalse(other.running("gestures"))
            other.request({"action": "autostart", "id": "gestures", "enabled": True})
            other.boot()
            self.assertTrue(other.running("gestures"))

    def test_invalid_preferences_are_reported_and_preserved(self):
        self.prefs.parent.mkdir()
        self.prefs.write_text('{"version": 1, "entries": {"gestures": "false"}}')
        controls = services_panel.Controller(self.env, cycle.child, self.catalog)
        response = controls.request({"action": "autostart", "id": "gestures", "enabled": False})
        self.assertFalse(response["autostartWritable"])
        self.assertIn('"false"', self.prefs.read_text())

    def test_unavailable_outside_lab(self):
        request = {"kind": "session-services", "action": "stop", "id": "gestures"}
        for env in ({}, dict(self.env, MNTG_TEST="1")):
            response = pickers.respond(json.dumps(request), env)
            self.assertFalse(response["data"]["available"])
