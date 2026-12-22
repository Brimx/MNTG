"""Integración del puente sin sockets de Wayland ni historial del usuario."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import clipboard
import gamebar
import pickers


class PickerWorkerTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.env = {"HOME": tmp.name, "PATH": "/usr/bin", "LANG": "C.UTF-8"}
        self.cmd = ["/usr/bin/python3", "-B", "-E", "-s", pickers.__file__]

    def run_worker(self, data, *args):
        return subprocess.run([*self.cmd, *args], env=self.env, input=data,
                              capture_output=True, check=True, timeout=5).stdout


class PickersTest(PickerWorkerTest):
    def request(self, action, **kwargs):
        data = json.dumps(dict(kind="clipboard", action=action, **kwargs)).encode()
        return json.loads(self.run_worker(data + b"\n"))

    def test_private_watcher(self):
        owner = Path(self.env["HOME"])
        shared = owner / ".cache/cliphist/db"
        shared.parent.mkdir(parents=True)
        shared.write_bytes(b"sentinel")
        self.assertTrue(self.request("settings", enabled=False, maxRows=1)["ok"])
        self.run_worker(b"omitir", "store")
        self.assertFalse(clipboard.db_path(self.env).exists())
        self.assertTrue(self.request("settings", enabled=True, maxRows=1)["ok"])
        self.run_worker(b"primera", "store")
        self.run_worker(b"segunda", "store")
        data = self.request("list")["data"]
        self.assertEqual(len(data["items"]), 1)
        self.assertEqual(data["items"][0]["preview"], "segunda")
        self.assertEqual(self.request("list", query="pmra")["data"]["items"][0]["preview"], "primera")
        self.assertFalse(self.request("wipe")["ok"])
        self.assertTrue(self.request("wipe", confirm=True)["ok"])
        self.assertEqual(self.request("list")["data"]["items"], [])
        self.assertEqual(shared.read_bytes(), b"sentinel")

    def test_sensitive_or_invalid_input(self):
        self.env["CLIPBOARD_STATE"] = "sensitive"
        self.run_worker(b"no guardar", "store")
        self.assertFalse(clipboard.db_path(self.env).exists())
        for line in (b"not-json", b"[]", b'{"kind":"other","query":"demo"}'):
            self.assertEqual(json.loads(self.run_worker(line)), {"ok": False})


class GamebarBridgeTest(PickerWorkerTest):
    def setUp(self):
        super().setUp()
        root = Path(self.env["HOME"])
        self.env.update(XDG_CONFIG_HOME=str(root / "config"), XDG_RUNTIME_DIR=str(root),
                        MNTG_TEST="1")

    def request(self, action, **kwargs):
        data = json.dumps(dict(kind="gamebar", action=action, **kwargs)).encode()
        return json.loads(self.run_worker(data + b"\n"))

    def test_status_without_changes_and_with_recording(self):
        first = self.request("status")
        self.assertTrue(first["ok"])
        self.assertFalse(first["data"]["config"]["game_mode"])
        self.assertIsNone(first["data"]["recording"])
        self.assertFalse(gamebar.config_path(self.env).exists())
        self.assertFalse(gamebar.mangohud_path(self.env).exists())

        recording = {"phase": "recording", "active": True}
        state = Path(self.env["XDG_RUNTIME_DIR"]) / "mntg-recording.json"
        state.write_text(json.dumps(recording), encoding="utf-8")
        self.assertEqual(self.request("status")["data"]["recording"], recording)

    def test_private_limit_and_profile(self):
        data = self.request("limit", fps_limit=60)["data"]
        self.assertEqual(data["config"]["fps_limit"], 60)
        self.assertIn("fps_limit=60", gamebar.mangohud_path(self.env).read_text())
        changes = {"fps_limit": 144, "show_fps": False}
        data = self.request("profile", game_id="steam:42", changes=changes)["data"]
        self.assertEqual(data["config"]["profiles"], {"steam:42": changes})
        self.assertEqual(data["config"]["fps_limit"], 60)

        for action, fields in (
            ("limit", {"fps_limit": True}),
            ("limit", {"fps_limit": 241}),
            ("profile", {"game_id": "../otro", "changes": changes}),
            ("profile", {"game_id": "steam:42", "changes": {"mangohud": "true"}}),
            ("profile", {"game_id": "steam:42", "changes": {"game_mode": True}}),
        ):
            with self.subTest(action=action, fields=fields):
                self.assertEqual(self.request(action, **fields), {"ok": False})
        self.assertEqual(self.request("status")["data"], data)

    def test_graphical_actions_require_live_mntg(self):
        self.env.update(MNTG_LAB="1", HYPRLAND_INSTANCE_SIGNATURE="fake", WAYLAND_DISPLAY="fake")
        self.assertEqual(self.request("mode", enabled=True), {"ok": False})
        self.assertEqual(self.request("capture"), {"ok": False})
        self.assertFalse(gamebar.config_path(self.env).exists())

    def test_graphical_actions_forward_only_valid_requests(self):
        self.env.pop("MNTG_TEST")
        self.env.update(MNTG_LAB="1", HYPRLAND_INSTANCE_SIGNATURE="fake", WAYLAND_DISPLAY="fake")
        with (patch.dict(os.environ, self.env, clear=True),
              patch.object(gamebar, "set_game_mode") as mode,
              patch.object(gamebar, "capture") as capture):
            def send(action, **fields):
                return pickers.respond(json.dumps(dict(kind="gamebar", action=action, **fields)))

            self.assertEqual(send("mode", enabled="true"), {"ok": False})
            self.assertEqual(send("capture", capture="region"), {"ok": False})
            mode.assert_not_called()
            capture.assert_not_called()
            self.assertTrue(send("mode", enabled=False)["ok"])
            self.assertTrue(send("capture", capture="screenshot")["ok"])
            mode.assert_called_once_with(False)
            capture.assert_called_once_with("screenshot")

            capture.side_effect = subprocess.CalledProcessError(1, ["grim"])
            self.assertEqual(send("capture"), {"ok": False})
