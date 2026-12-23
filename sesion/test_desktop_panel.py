"""El menú se prueba sin lanzar aplicaciones ni recargar el escritorio."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import desktop_panel as panel
import pickers


class DesktopTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.path = self.home / "config/mntg/windows.conf"
        self.env = dict(HOME=tmp.name, XDG_CONFIG_HOME=str(self.home / "lab"),
                        MNTG_WINDOW_PREFS=str(self.path), MNTG_LAB="1",
                        HYPRLAND_INSTANCE_SIGNATURE="simulado")
        self.changes = dict(action="apply", original=panel.DEFAULTS,
                            values=dict(panel.DEFAULTS, music=0, rounding=0, border=4, shadow=0))

    def test_read_and_apply(self):
        response = pickers.respond(json.dumps(dict(kind="desktop", action="status")), self.env)
        self.assertEqual(response["data"]["values"], panel.DEFAULTS)
        with patch.object(panel, "_reload") as reload:
            panel.handle(self.changes, self.env)
            reload.assert_called_once()
            with self.assertRaises(ValueError):
                panel.handle(self.changes, self.env)
        self.assertEqual(panel.handle({"action":"status"}, self.env)["values"], self.changes["values"])
        code = """
        local v = require("variables")
        assert(v.windowRounding == 0 and v.windowBorderSize == 4 and not v.shadowEnabled)
        local targets = {}
        hl = {workspace_rule = function() end, window_rule = function(rule)
            if rule.workspace then targets[rule.workspace] = true end
        end, layer_rule = function() end}
        require("rules")
        assert(not targets["special:music"] and targets["special:sysmon"])
        """
        subprocess.run(["/usr/bin/lua", "-"], input=code, text=True, check=True, env=self.env,
                       cwd=Path(__file__).parent / "hypr", timeout=4)

    def test_refuse_invalid_and_outside_lab(self):
        for command in ("terminal", "folder", "apply"):
            with self.assertRaises(ValueError):
                panel.handle(dict(self.changes, action=command), dict(self.env, MNTG_TEST="1"))
        for value in (-1, 7, True, "1;"):
            with self.assertRaises(ValueError):
                panel.handle(dict(self.changes, values=dict(panel.DEFAULTS, border=value)), self.env)
        self.assertFalse(self.path.exists())

    def test_failed_reload_rolls_back(self):
        with patch.object(panel, "_reload", side_effect=[OSError(), None]) as reload:
            with self.assertRaises(OSError):
                panel.handle(self.changes, self.env)
            self.assertEqual(reload.call_count, 2)
        self.assertFalse(self.path.exists())

    def test_folder_and_terminal(self):
        directory = self.home / "Carpeta personal"
        directory.mkdir()
        with patch.object(panel.subprocess, "run") as run, patch.object(panel.subprocess, "Popen") as popen:
            run.return_value.stdout = str(directory) + "\n"
            panel.handle({"action":"folder"}, self.env)
            self.assertEqual(popen.call_args.args[0], ["/usr/bin/thunar", str(directory)])
            run.return_value.stdout = "relativa"
            panel.handle({"action":"terminal"}, self.env)
            self.assertEqual(popen.call_args.kwargs["cwd"], self.home)
            self.assertEqual(popen.call_args.args[0][0], "/usr/bin/foot")
