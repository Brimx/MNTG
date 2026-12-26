from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import launcher


class LauncherTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.home = self.root / "home"
        self.home.mkdir()
        self.user_apps = self.home / ".local/share/applications"
        self.system_apps = self.root / "system/applications"
        self.bin = self.root / "bin"
        for folder in (self.user_apps, self.system_apps, self.bin):
            folder.mkdir(parents=True)
        self.script = self.bin / "script.sh"
        self.script.write_text("#!/bin/sh\nexit 0\n")
        self.script.chmod(0o755)
        self.binary = self.bin / "editor"
        self.binary.write_bytes(b"\x7fELF")
        self.binary.chmod(0o755)
        self.env = {
            "HOME": str(self.home),
            "XDG_DATA_HOME": str(self.home / ".local/share"),
            "XDG_DATA_DIRS": str(self.root / "system"),
            "XDG_CONFIG_HOME": str(self.home / ".config"),
            "XDG_STATE_HOME": str(self.home / ".local/state"),
            "LANG": "es_CO.UTF-8",
            "PATH": str(self.bin) + ":/usr/bin",
            "MNTG_TERMINAL": "foot",
        }

    def write(self, base, name, text):
        path = base / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        return path

    def base_catalog(self):
        self.write(self.system_apps, "firefox.desktop", """
[Desktop Entry]
Type=Application
Name=Firefox
Name[es]=Navegador
Comment=Navegador web
Exec=/usr/bin/firefox %u
Icon=firefox
Categories=Network;WebBrowser;
Keywords=internet;web;
Actions=new-window;
[Desktop Action new-window]
Name=Ventana nueva
Exec=/usr/bin/firefox --new-window
""")
        self.write(self.system_apps, "musica.desktop", """
[Desktop Entry]
Type=Application
Name=Música
Exec=música --play %F
Icon=music
Categories=AudioVideo;Audio;
""")
        self.write(self.system_apps, "hidden.desktop", """
[Desktop Entry]
Type=Application
Name=Oculta
Exec=hidden
Hidden=true
""")
        self.write(self.system_apps, "nodisplay.desktop", """
[Desktop Entry]
Type=Application
Name=Sin menú
Exec=nodisplay
NoDisplay=true
""")
        self.write(self.system_apps, "missing.desktop", """
[Desktop Entry]
Type=Application
Name=Rota
Exec=rota
TryExec=no-existe
""")
        self.write(self.system_apps, "quoted.desktop", """
[Desktop Entry]
Type=Application
Name=Comillas
Exec="/opt/My App/bin" --flag "%f" %i %c %k 100%%
Terminal=true
Icon=icono
Path=/tmp
""")

    def test_catalog_parsing_and_precedence(self):
        self.base_catalog()
        self.write(self.system_apps, "dup.desktop", """
[Desktop Entry]
Type=Application
Name=Sistema
Exec=dup
""")
        self.write(self.user_apps, "dup.desktop", """
[Desktop Entry]
Type=Application
Name=Usuario
Exec=dup
""")
        self.write(self.system_apps, "extra/foo.desktop", """
[Desktop Entry]
Type=Application
Name=Anidada
Exec=foo
""")
        self.write(self.system_apps, "invalid.desktop", """
[Desktop Entry]
Type=Application
Name=Campo raro
Exec=app %z
""")
        entries = launcher.catalog(self.env)
        ids = {entry["id"] for entry in entries}
        self.assertNotIn("hidden", ids)
        self.assertNotIn("nodisplay", ids)
        self.assertNotIn("invalid", ids)
        self.assertIn("extra-foo", ids)
        self.assertIn("missing", ids)
        by_id = {entry["id"]: entry for entry in entries}
        self.assertEqual(by_id["dup"]["name"], "Usuario")
        self.assertEqual(by_id["firefox"]["name"], "Navegador")
        self.assertEqual(by_id["firefox"]["actions"][0]["name"], "Ventana nueva")
        self.assertEqual(by_id["firefox"]["actions"][0]["exec_argv"],
                         ["/usr/bin/firefox", "--new-window"])
        self.assertFalse(by_id["missing"]["available"])
        quoted = by_id["quoted"]
        self.assertEqual(quoted["exec_argv"],
                         ["/opt/My App/bin", "--flag", "--icon", "icono", "Comillas",
                          str(self.system_apps / "quoted.desktop"), "100%"])
        self.assertTrue(quoted["terminal"])
        self.assertEqual(quoted["working_dir"], "/tmp")

    def test_no_display_can_be_looked_up_but_catalog_hides_it(self):
        self.base_catalog()
        entry = launcher.lookup("nodisplay", self.env)
        self.assertIsNotNone(entry)
        self.assertTrue(entry["no_display"])
        self.assertNotIn("nodisplay", {item["id"] for item in launcher.catalog(self.env)})

    def test_search_normalizes_accents_and_skips_unavailable(self):
        self.base_catalog()
        self.assertEqual([entry["id"] for entry in launcher.search("musica", self.env)], ["musica"])
        self.assertEqual([entry["id"] for entry in launcher.search("web", self.env)][0], "firefox")
        self.assertEqual(launcher.search("rota", self.env), [])
        self.assertEqual(launcher.search("", self.env), [])

    def test_executable_location_explains_indirect_entries(self):
        self.base_catalog()
        self.write(self.user_apps, "flatpak.desktop", """
[Desktop Entry]
Type=Application
Name=Flatpak
Exec=flatpak run org.example.App
""")
        self.write(self.user_apps, "script.desktop", f"""
[Desktop Entry]
Type=Application
Name=Script
Exec={self.script}
""")
        self.write(self.user_apps, "bin.desktop", """
[Desktop Entry]
Type=Application
Name=Binario
Exec=editor
""")
        self.assertIn("indirecta", launcher.executable_info(
            launcher.lookup("flatpak", self.env), self.env)["reason"])
        self.assertIn("Script", launcher.executable_info(
            launcher.lookup("script", self.env), self.env)["reason"])
        info = launcher.executable_info(launcher.lookup("bin", self.env), self.env)
        self.assertEqual(info["path"], str(self.binary.resolve()))
        self.assertEqual(info["reason"], "")

    def test_launch_command_workspaces_terminal_and_cwd(self):
        self.base_catalog()
        entry = launcher.lookup("firefox", self.env)
        command = launcher.launch_command(entry, self.env)
        self.assertEqual(command[:2], ["/usr/bin/hyprctl", "eval"])
        self.assertIn("hl.dispatch(hl.dsp.exec_cmd(", command[2])
        self.assertNotIn("workspace", command[2])
        self.assertIn("/usr/bin/firefox", command[2])
        command = launcher.launch_command(entry, self.env, workspace="special:music", follow=False)
        self.assertIn('workspace = "special:music silent"', command[2])
        with self.assertRaisesRegex(ValueError, "segundo plano"):
            launcher.launch_command(entry, self.env, follow=False)
        quoted = launcher.lookup("quoted", self.env)
        command = launcher.launch_command(quoted, self.env)
        self.assertIn("foot -e", command[2])
        self.assertIn("cd -- /tmp && exec", command[2])
        quoted["working_dir"] = "/ruta/que/no-existe"
        with self.assertRaisesRegex(ValueError, "directorio"):
            launcher.launch_command(quoted, self.env)

    def test_launch_escapes_shell_and_lua_characters(self):
        self.write(self.user_apps, "rara.desktop", r"""
[Desktop Entry]
Type=Application
Name=Rara
Exec=/usr/bin/rara "$(touch /tmp/x)" "a\"b" 'c d'
""")
        entry = launcher.lookup("rara", self.env)
        self.assertIsNotNone(entry)
        command = launcher.launch_command(entry, self.env)
        lua = command[2]
        self.assertIn("'$(touch /tmp/x)'", lua)
        self.assertIn("'a\\\"b'", lua)
        self.assertIn("'c d'", lua)
        self.assertNotIn('$(touch /tmp/x)"', lua)

    def test_launch_records_recent_only_after_success(self):
        self.base_catalog()
        calls = []
        launcher.launch("firefox", self.env, workspace="2", runner=calls.append)
        self.assertEqual(len(calls), 1)
        self.assertEqual(launcher.load_recents(self.env), ["firefox"])
        launcher.launch("musica", self.env, runner=calls.append)
        self.assertEqual(launcher.load_recents(self.env), ["musica", "firefox"])

        def fail(_command):
            raise OSError("fallo")

        with self.assertRaises(OSError):
            launcher.launch("firefox", self.env, runner=fail)
        self.assertEqual(launcher.load_recents(self.env), ["musica", "firefox"])

        preferences = launcher.load_preferences(self.env)
        preferences["recents_enabled"] = False
        launcher.save_preferences(preferences, self.env)
        launcher.launch("firefox", self.env, runner=calls.append)
        self.assertEqual(launcher.load_recents(self.env), ["musica", "firefox"])

    def test_damaged_preferences_do_not_block_launching(self):
        self.base_catalog()
        path = launcher.preferences_path(self.env)
        path.parent.mkdir(parents=True)
        for damaged in ("{roto", '{"version": 2, "order": []}'):
            path.write_text(damaged)
            calls = []
            with patch.object(launcher.sys, "stderr"):
                launcher.launch("firefox", self.env, runner=calls.append)
            self.assertEqual(len(calls), 1)
            self.assertFalse(path.exists())
            kept = list(path.parent.glob("launcher.json.corrupto-*"))
            self.assertEqual([item.read_text() for item in kept], [damaged])
            kept[0].unlink()

    def test_preferences_validation_and_atomic_private_files(self):
        self.base_catalog()
        self.assertEqual(launcher.load_preferences(self.env)["order"], [])
        data = {
            "version": 1,
            "recents_enabled": True,
            "order": [
                {"type": "app", "id": "firefox"},
                {"type": "folder", "name": " Creación ", "apps": ["zed", "obsidian"]},
            ],
        }
        saved = launcher.save_preferences(data, self.env)
        self.assertEqual(saved["order"][1]["name"], "Creación")
        self.assertEqual(launcher.load_preferences(self.env), saved)
        path = launcher.preferences_path(self.env)
        self.assertEqual(path.stat().st_mode & 0o777, 0o600)
        for invalid in (
            {"version": 2, "order": []},
            {"version": 1, "order": [{"type": "app", "id": "firefox"},
                                      {"type": "app", "id": "firefox"}]},
            {"version": 1, "order": [{"type": "folder", "name": "", "apps": []}]},
            {"version": 1, "order": [{"type": "folder", "name": "A", "apps": ["x"]},
                                      {"type": "app", "id": "x"}]},
        ):
            with self.assertRaises(ValueError):
                launcher.validate_preferences(invalid)
        resolved = launcher.resolved_pins(saved, launcher.catalog(self.env))
        self.assertEqual(resolved[0]["available"], True)
        self.assertEqual(resolved[1]["apps"][0]["available"], False)

    def test_recents_limit_and_clear(self):
        for number in range(35):
            launcher.add_recent(f"app-{number}", self.env)
        recents = launcher.load_recents(self.env)
        self.assertEqual(len(recents), launcher.MAX_RECENT)
        self.assertEqual(recents[0], "app-34")
        launcher.add_recent("app-20", self.env)
        self.assertEqual(launcher.load_recents(self.env)[0], "app-20")
        launcher.clear_recents(self.env)
        self.assertEqual(launcher.load_recents(self.env), [])


    def test_app_theme_override_for_firefox_and_thunar(self):
        import app_theme
        self.base_catalog()
        self.write(self.system_apps, "thunar.desktop", """
[Desktop Entry]
Type=Application
Name=Thunar
Exec=/usr/bin/thunar %F
""")
        self.env["MNTG_FIREFOX"] = str(self.binary)
        self.env["MNTG_THUNAR"] = str(self.binary)
        original = launcher.launch_command(launcher.lookup("firefox", self.env), self.env)
        self.assertNotIn("--profile", original[2])
        self.assertTrue(app_theme.handle({"action": "set", "app": "firefox", "enabled": True}, self.env)["apps"]["firefox"]["enabled"])
        command = launcher.launch_command(launcher.lookup("firefox", self.env), self.env)
        self.assertIn("--new-instance", command[2])
        self.assertIn("--profile", command[2])
        self.assertIn(str(app_theme.apps_root(self.env) / "firefox/profile"), command[2])
        self.assertTrue(app_theme.handle({"action": "set", "app": "thunar", "enabled": True}, self.env)["apps"]["thunar"]["enabled"])
        command = launcher.launch_command(launcher.lookup("thunar", self.env), self.env)
        self.assertIn("/usr/bin/env", command[2])
        self.assertIn("XDG_CONFIG_HOME=", command[2])
        self.assertIn("FONTCONFIG_FILE=", command[2])
        self.assertIn("/usr/bin/thunar", command[2])

if __name__ == "__main__":
    unittest.main()
