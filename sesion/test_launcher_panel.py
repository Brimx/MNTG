"""Contrato JSON del lanzador con catálogo y estado aislados."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import launcher
import pickers


class LauncherPanelTest(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name)
        self.env = {
            "HOME": temporary.name,
            "XDG_CONFIG_HOME": str(self.root / "config"),
            "XDG_STATE_HOME": str(self.root / "state"),
            "XDG_DATA_HOME": str(self.root / "data"),
            "XDG_DATA_DIRS": str(self.root / "system"),
            "MNTG_TEST": "1",
        }
        self.binary = self.root / "editor"
        self.binary.write_bytes(b"\x7fELF")
        self.binary.chmod(0o700)
        self.desktop = self.write(
            "data", "editor",
            f"Name=Edición\nGenericName=Editor de textos\nExec={self.binary} %U\n"
            f"Terminal=true\nPath={self.root}\nActions=new;\n"
            f"[Desktop Action new]\nName=Ventana nueva\nExec={self.binary} --new\n",
        )
        self.write("system", "editor", "Name=Versión del sistema\nExec=/usr/bin/false\n")

    def write(self, source, app_id, content):
        path = self.root / source / "applications" / f"{app_id}.desktop"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("[Desktop Entry]\nType=Application\n" + content, encoding="utf-8")
        return path

    def request(self, action, *, subprocess_worker=False, **fields):
        line = json.dumps(dict(kind="launcher", action=action, **fields))
        if subprocess_worker:
            worker = subprocess.run(
                ["/usr/bin/python3", "-B", pickers.__file__], input=line + "\n", text=True,
                env=self.env, capture_output=True, check=True, timeout=5,
            )
            response = json.loads(worker.stdout)
        else:
            response = pickers.respond(line, self.env)
        self.assertTrue(response["ok"])
        return response["data"]

    def test_list_search_and_xdg_precedence(self):
        self.write("system", "hidden", "Name=Oculto\nExec=/usr/bin/false\n")
        self.write("data", "hidden", "Hidden=true\n")
        data = self.request("list", subprocess_worker=True)
        self.assertEqual(len(data["entries"]), 1)
        entry = data["entries"][0]
        self.assertEqual(entry["id"], "editor")
        self.assertEqual(entry["name"], "Edición")
        self.assertEqual(entry["alias"], "Editor de textos")
        self.assertEqual(entry["actions"], [{"id": "new", "name": "Ventana nueva"}])
        self.assertNotIn("exec_argv", entry)
        self.assertEqual(self.request("search", query="edicion")["entries"], [entry])
        self.assertEqual(self.request("search", query="textos")["entries"], [entry])
        self.assertEqual(self.request("search", query="otro")["entries"], [])

    def test_state_and_validation(self):
        launcher.save_preferences({"version": 1, "order": []}, self.env)
        prefs = self.request("list")["preferences"]
        self.assertEqual(prefs["min_rows"], 3)
        prefs.update(recents_enabled=False, min_rows=4, max_rows=8,
                     order=[{"type": "folder", "name": " Prueba ", "apps": ["editor", "ausente"]}])
        saved = self.request("save", preferences=prefs)["preferences"]
        self.assertEqual(saved["order"][0], {"type": "folder", "name": "Prueba", "apps": ["editor", "ausente"]})
        self.assertEqual(saved, self.request("list")["preferences"])
        self.assertIn("error", self.request("save", preferences=dict(prefs, min_rows=8, max_rows=4)))
        self.assertEqual(saved, self.request("list")["preferences"])
        launcher.add_recent("editor", self.env)
        launcher.add_recent("otro", self.env)
        self.assertEqual(self.request("forget", id="editor")["recents"], ["otro"])
        self.assertEqual(self.request("clear")["recents"], [])
        self.assertEqual(launcher.recents_path(self.env).stat().st_mode & 0o777, 0o600)

    def test_test_mode_simulates_launch_and_reveal_without_effects(self):
        with (patch("launcher.subprocess.run") as run,
              patch("launcher_panel.subprocess.Popen") as start):
            self.assertEqual(self.request("launch", id="editor", workspace="special:work",
                                          follow=False, desktopAction="new"), {"launched": True})
            self.assertEqual(self.request("reveal", id="editor", which="desktop", copy=True),
                             {"path": str(self.desktop)})
            self.assertEqual(self.request("reveal", id="editor", which="executable"),
                             {"path": str(self.binary)})
            run.assert_not_called()
            start.assert_not_called()
        self.assertFalse(launcher.recents_path(self.env).exists())
        for fields in ({"desktopAction": "missing"}, {"follow": False}, {"workspace": True},
                       {"workspace": "2 silent"}, {"follow": "false"}):
            self.assertIn("error", self.request("launch", id="editor", **fields))

    def test_effects_require_private_session_and_use_its_environment(self):
        del self.env["MNTG_TEST"]
        with (patch.dict(os.environ, {}, clear=True),
              patch("launcher.subprocess.run") as run):
            self.assertIn("error", self.request("launch", id="editor"))
            run.assert_not_called()
            self.env.update(MNTG_LAB="1", HYPRLAND_INSTANCE_SIGNATURE="isolated",
                            WAYLAND_DISPLAY="isolated")
            launched = self.request("launch", id="editor", workspace=4,
                                    follow=False, desktopAction="new")
            self.assertEqual(launched, {"launched": True})
            (command,), options = run.call_args
            self.assertEqual(options["env"], self.env)
            self.assertIn("foot -e", command[2])
            self.assertIn("--new", command[2])
            self.assertIn('workspace = "4 silent"', command[2])
            self.assertIn(f"cd -- {self.root} && exec", command[2])
            self.assertEqual(launcher.load_recents(self.env), ["editor"])

    def test_reveal_only_opens_parent_in_private_session(self):
        del self.env["MNTG_TEST"]
        self.env.update(MNTG_LAB="1", HYPRLAND_INSTANCE_SIGNATURE="isolated", WAYLAND_DISPLAY="isolated")
        with patch.dict(os.environ, {}, clear=True), patch("subprocess.Popen") as start:
            self.request("reveal", id="editor", which="desktop")
            (argv,), options = start.call_args
            self.assertIn(argv[0], ("/usr/bin/thunar", "/usr/bin/xdg-open"))
            self.assertEqual(argv[1:], [str(self.desktop.parent)])
            self.assertEqual(options["env"], self.env)

    def test_indirect_executables_report_reason(self):
        self.write("data", "remote", "Name=Remota\nExec=/usr/bin/false\nDBusActivatable=true\n")
        self.write("data", "flatpak", "Name=Flatpak\nExec=flatpak run org.example.App\n")
        for app_id, reason in (("remote", "D-Bus"), ("flatpak", "indirecta")):
            data = self.request("reveal", id=app_id, which="executable")
            self.assertIn(reason, data["error"])


if __name__ == "__main__":
    unittest.main()
