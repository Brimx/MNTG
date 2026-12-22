import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from types import SimpleNamespace

import pickers
from adapters import rgb


class RgbTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.tool = self.root / "vrgb"
        self.tool.write_text("#!/bin/sh\nexit 0\n")
        self.tool.chmod(0o755)
        self.env = {"MNTG_TEST": "1", "MNTG_RGB": str(self.tool), "PATH": "/usr/bin"}
        self.calls = []

    def runner(self, argv, env):
        self.calls.append(argv)
        if len(argv) == 2 and argv[1] == "status":
            return SimpleNamespace(returncode=0, stdout=(
                "Model: ASUS Vivobook\nConfirmed on: ASUS Vivobook S14\nOEM rainbow: supported\n"
                "Saved color: #4f8bff\nSaved brightness: 72 %\nLast-on brightness: 60 %\n"
                "Saved mode: host/static\n"))
        return SimpleNamespace(returncode=0, stdout="", stderr="")

    def test_status_parse_and_unavailable_fallback(self):
        data = rgb.handle({"action": "status"}, self.env, self.runner)
        self.assertTrue(data["available"])
        self.assertEqual(data["model"], "ASUS Vivobook")
        self.assertEqual(data["color"], "4f8bff")
        self.assertEqual(data["brightness"], 72)
        self.assertTrue(data["rainbow"])
        missing = rgb.handle({"action": "status"}, {"MNTG_TEST": "1", "PATH": "/usr/bin"})
        self.assertFalse(missing["available"])
        self.assertEqual(missing["color"], None)
        self.assertEqual(missing["error"], "Sin proveedor RGB compatible")

    def test_actions_validate_and_run(self):
        self.assertEqual(rgb.handle({"action": "color", "color": "AA1122"}, self.env, self.runner),
                         {"ok": True, "action": "color"})
        self.assertEqual(self.calls[-1][-2:], ["set", "aa1122"])
        rgb.handle({"action": "brightness", "percent": 40}, self.env, self.runner)
        self.assertEqual(self.calls[-1][-2:], ["brightness", "40"])
        rgb.handle({"action": "rainbow", "enabled": False}, self.env, self.runner)
        self.assertEqual(self.calls[-1][-2:], ["rainbow", "off"])
        rgb.handle({"action": "restore"}, self.env, self.runner)
        self.assertEqual(self.calls[-1][-1], "restore")
        for request in ({"action": "color", "color": "#fff"}, {"action": "color", "color": "zzzzzz"},
                        {"action": "brightness", "percent": 101}, {"action": "brightness", "percent": True},
                        {"action": "rainbow", "enabled": 1}, {"action": "other"}):
            with self.assertRaises(ValueError, msg=request):
                rgb.handle(request, self.env, self.runner)

    def test_preflight_does_not_rewrite_corrupt_config(self):
        env = dict(self.env, HOME=str(self.root), MNTG_LAB="1")
        path = self.root / ".config/vrgb/config.json"
        path.parent.mkdir(parents=True)
        path.write_text("incompleto")
        with patch.object(rgb, "_run") as run:
            self.assertFalse(rgb.status(env)["available"])
            run.assert_not_called()
        self.assertEqual(path.read_text(), "incompleto")

    def test_rainbow_needs_access_before_invoking_provider(self):
        env = dict(self.env, HOME=str(self.root), MNTG_LAB="1", MNTG_TEST="")
        with patch.object(rgb, "_rainbow_access", return_value=False), patch.object(rgb, "_run") as run:
            run.return_value = self.runner(["vrgb", "status"], env)
            self.assertFalse(rgb.status(env)["rainbow"])
            with self.assertRaises(ValueError):
                rgb.handle({"action":"rainbow", "enabled":True}, env)
            run.assert_called_once()

    def test_failure_and_pickers_route(self):
        def fail(_argv, _env):
            raise OSError("fallo")
        with self.assertRaisesRegex(ValueError, "aplicar"):
            rgb.handle({"action": "color", "color": "112233"}, self.env, fail)
        response = pickers.respond(json.dumps({"kind": "rgb", "action": "status"}), env=self.env)
        self.assertTrue(response["ok"])
        self.assertTrue(response["data"]["available"])


if __name__ == "__main__":
    unittest.main()
