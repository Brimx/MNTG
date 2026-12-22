import json
from pathlib import Path
import stat
import tempfile
import unittest

import app_theme
import appearance
import launcher
import pickers


class AppThemeTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.home = self.root / "home"
        self.config = self.home / ".config"
        self.config.mkdir(parents=True)
        self.shared_thunar = self.config / "Thunar"
        self.shared_thunar.mkdir()
        (self.shared_thunar / "accels.scm").write_text("(gtk_accel_path \"<Actions>/ThunarActions/foo\" \"<Alt>1\")\n")
        (self.shared_thunar / "uca.xml").write_text("<actions></actions>\n")
        gtk = self.config / "gtk-3.0"
        gtk.mkdir()
        (gtk / "bookmarks").write_text("file:///home/prueba/Documentos Documentos\n")
        (self.config / "user-dirs.dirs").write_text('XDG_DOCUMENTS_DIR="$HOME/Documentos"\n')
        self.fake_bin = self.root / "bin"
        self.fake_bin.mkdir()
        self.firefox = self.fake_bin / "firefox"
        self.thunar = self.fake_bin / "thunar"
        for path in (self.firefox, self.thunar):
            path.write_text("#!/bin/sh\nexit 0\n")
            path.chmod(0o755)
        self.fonts = self.root / "fonts"
        self.fonts.mkdir()
        self.env = {
            "HOME": str(self.home),
            "XDG_CONFIG_HOME": str(self.config),
            "XDG_DATA_HOME": str(self.home / ".local/share"),
            "MNTG_FIREFOX": str(self.firefox),
            "MNTG_THUNAR": str(self.thunar),
            "MNTG_FONTS": str(self.fonts),
            "PATH": str(self.fake_bin) + ":/usr/bin",
        }
        self.theme = appearance.derive_theme()
        appearance.commit(self.theme, env=self.env)

    def test_status_defaults_and_palette_follow_appearance(self):
        result = app_theme.handle({"action": "status"}, self.env)
        self.assertEqual(result["version"], 1)
        self.assertEqual(result["palette"]["accent"], "#" + self.theme["primary"])
        self.assertEqual(result["palette"]["surface"], "#" + self.theme["surfaceContainer"])
        for app in app_theme.APPS:
            info = result["apps"][app]
            self.assertFalse(info["enabled"])
            self.assertFalse(info["prepared"])
            self.assertTrue(info["available"])
        self.assertFalse(app_theme.apps_root(self.env).exists())

    def test_firefox_private_profile_and_launch_override(self):
        result = app_theme.handle({"action": "set", "app": "firefox", "enabled": True}, self.env)
        info = result["apps"]["firefox"]
        self.assertTrue(info["enabled"])
        self.assertTrue(info["prepared"])
        profile = app_theme.apps_root(self.env) / "firefox/profile"
        chrome = profile / "chrome/userChrome.css"
        content = profile / "chrome/userContent.css"
        user = profile / "user.js"
        for path in (chrome, content, user):
            self.assertTrue(path.is_file())
            self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
        self.assertIn(self.theme["primary"], chrome.read_text())
        self.assertIn("toolkit.legacyUserProfileCustomizations.stylesheets", user.read_text())
        self.assertEqual(info["command"][:3], [str(self.firefox), "--new-instance", "--profile"])
        entry = {"id": "firefox", "exec_argv": [str(self.firefox), "%u"]}
        override = app_theme.launch_override(entry, self.env)
        self.assertEqual(override["argv"][:4], [str(self.firefox), "--new-instance", "--profile", str(profile)])
        self.assertEqual(override["argv"][4], "%u")
        app_theme.handle({"action": "set", "app": "firefox", "enabled": False}, self.env)
        self.assertIsNone(app_theme.launch_override(entry, self.env))
        result = app_theme.handle({"action": "reset", "app": "firefox"}, self.env)
        self.assertFalse(result["apps"]["firefox"]["enabled"])
        self.assertFalse((app_theme.apps_root(self.env) / "firefox").exists())

    def test_thunar_private_overlay_preserves_shared_config(self):
        before = {path.name: path.read_bytes() for path in self.shared_thunar.iterdir()}
        result = app_theme.handle({"action": "set", "app": "thunar", "enabled": True}, self.env)
        info = result["apps"]["thunar"]
        self.assertTrue(info["enabled"] and info["prepared"])
        overlay = app_theme.apps_root(self.env) / "thunar/config"
        for version in (3, 4):
            css = overlay / f"gtk-{version}.0/gtk.css"
            settings = overlay / f"gtk-{version}.0/settings.ini"
            self.assertTrue(css.is_file() and settings.is_file())
            self.assertIn(self.theme["primary"], css.read_text())
            self.assertIn("gtk-application-prefer-dark-theme=1", settings.read_text())
        self.assertEqual((overlay / "Thunar/accels.scm").read_bytes(), before["accels.scm"])
        self.assertEqual((overlay / "Thunar/uca.xml").read_bytes(), before["uca.xml"])
        self.assertIn("/Documentos", (overlay / "gtk-3.0/bookmarks").read_text())
        self.assertIn("XDG_DOCUMENTS_DIR", (overlay / "user-dirs.dirs").read_text())
        self.assertEqual({path.name: path.read_bytes() for path in self.shared_thunar.iterdir()}, before)
        self.assertFalse((self.config / "mntg/firefox").exists())
        fonts = app_theme.apps_root(self.env) / "fonts/fonts.conf"
        self.assertTrue(fonts.is_file())
        self.assertIn(str(self.fonts), fonts.read_text())
        entry = {"id": "thunar", "exec_argv": [str(self.thunar), "%F"]}
        override = app_theme.launch_override(entry, self.env)
        self.assertEqual(override["argv"], [str(self.thunar), "%F"])
        self.assertEqual(override["env"]["XDG_CONFIG_HOME"], str(overlay))
        self.assertEqual(override["env"]["FONTCONFIG_FILE"], str(fonts))
        self.assertIn(self.theme["primary"], (overlay / "gtk-3.0/gtk.css").read_text())
        result = app_theme.handle({"action": "reset", "app": "thunar"}, self.env)
        self.assertFalse(result["apps"]["thunar"]["enabled"])
        self.assertFalse((app_theme.apps_root(self.env) / "thunar").exists())

    def test_validation_corrupt_settings_and_atomic_file(self):
        path = app_theme.settings_path(self.env)
        self.assertFalse(path.exists())
        with self.assertRaises(ValueError):
            app_theme.handle({"action": "set", "app": "other", "enabled": True}, self.env)
        with self.assertRaises(ValueError):
            app_theme.handle({"action": "set", "app": "firefox", "enabled": 1}, self.env)
        with self.assertRaises(ValueError):
            app_theme.handle({"action": "unknown"}, self.env)
        app_theme.handle({"action": "set", "app": "firefox", "enabled": True}, self.env)
        self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
        path.write_text("roto")
        with self.assertRaises(ValueError):
            app_theme.load_settings(self.env)
        with self.assertRaises(ValueError):
            app_theme.prepare(self.env, "other")

    def test_pickers_route_and_invalid_reset(self):
        response = pickers.respond(json.dumps({"kind": "app_theme", "action": "status"}), env=self.env)
        self.assertTrue(response["ok"])
        self.assertIn("firefox", response["data"]["apps"])
        invalid = pickers.respond(json.dumps({"kind": "app_theme", "action": "set",
                                              "app": "thunar", "enabled": "yes"}), env=self.env)
        self.assertEqual(invalid, {"ok": False})
        self.assertFalse(app_theme.settings_path(self.env).exists())
        result = app_theme.handle({"action": "reset"}, self.env)
        self.assertFalse(any(item["enabled"] for item in result["apps"].values()))

    def test_fontconfig_escapes_private_paths_and_disabled_apps_stay_untouched(self):
        directory = self.root / "fuentes & datos"
        directory.mkdir()
        env = dict(self.env, MNTG_FONTS=str(directory))
        text = app_theme.fontconfig_xml(env)
        self.assertIn("&amp;", text)
        self.assertNotIn(str(directory), text)
        self.assertIsNone(app_theme.launch_override({"id": "firefox", "exec_argv": [str(self.firefox)]}, env))
        self.assertIsNone(app_theme.launch_override({"id": "otro", "exec_argv": ["/usr/bin/otro"]}, env))

    def test_launcher_uses_private_profile_only_when_enabled(self):
        entry = {"id": "firefox", "exec_argv": [str(self.firefox), "%u"]}
        command = launcher.launch_command(entry, self.env)
        self.assertNotIn("--profile", command[2])
        app_theme.handle({"action": "set", "app": "firefox", "enabled": True}, self.env)
        command = launcher.launch_command(entry, self.env)
        self.assertIn("--new-instance", command[2])
        self.assertIn("--profile", command[2])


if __name__ == "__main__":
    unittest.main()
