"""Pruebas de Ajustes con configuración temporal y consultas simuladas."""
import json
from pathlib import Path
import stat
import tempfile
import unittest
from unittest.mock import patch

import pickers
import settings_info
from test_pickers import PickerWorkerTest


class SettingsBridgeTest(PickerWorkerTest):
    def setUp(self):
        super().setUp()
        self.env.update(MNTG_TEST="1", MNTG_LAB="1", MNTG_SHELL="simulado",
                        XDG_CONFIG_HOME=str(Path(self.env["HOME"]) / "config"))

    def request(self, action, **fields):
        request = dict(kind="settings", action=action, **fields)
        return json.loads(self.run_worker(json.dumps(request).encode() + b"\n"))

    def test_all_info_pages(self):
        for page in settings_info.PAGES:
            with self.subTest(page=page):
                result = self.request("info", page=page)
                self.assertTrue(result["ok"], result)
                self.assertTrue(result["data"]["rows"])
                for row in result["data"]["rows"]:
                    fields = {"title", "value", "detail"}
                    if page == "shortcuts" and "dedos ·" in row["title"]:
                        self.assertIs(row["gesture"], True)
                        fields.add("gesture")
                    elif page == "shortcuts":
                        self.assertIn(row["group"], settings_info.SHORTCUT_GROUPS)
                        fields.add("group")
                    self.assertLessEqual(set(row), fields)
                    self.assertIsInstance(row["title"], str)
                    self.assertIsInstance(row["value"], str)
                    if "detail" in row:
                        self.assertIsInstance(row["detail"], str)
        self.assertEqual(self.request("info", page="unknown"), {"ok": False})
        self.assertEqual(self.request("delete"), {"ok": False})
        self.assertFalse(Path(self.env["XDG_CONFIG_HOME"]).exists())

    def test_shortcuts_and_keyboard_use_mntg_lua(self):
        rows = {row["title"]: row["value"] for row in self.request("info", page="shortcuts")["data"]["rows"]}
        self.assertEqual(rows["SUPER + Tab"], "Vista general")
        self.assertEqual(rows["CTRL + SUPER + 2"], "Cambiar de decena manteniendo la posición")
        self.assertEqual(rows["4 dedos · Abajo"], "Silenciar audio")
        self.assertNotIn("SUPER + W", rows)
        self.assertNotIn("SUPER + SHIFT + S", rows)
        rows = {row["title"]: row["value"] for row in self.request("info", page="keyboard")["data"]["rows"]}
        self.assertEqual(rows["Distribuciones configuradas"], "us, latam")
        self.assertEqual(rows["Frecuencia de repetición"], "35 Hz")
        self.assertEqual(rows["Distribución activa"], "Desconocido")

    def test_geometry_persists_privately_and_recovers_invalid_file(self):
        self.assertEqual(self.request("geometry")["data"], {"width": 960, "height": 660})
        size = {"width": 1100, "height": 720}
        self.assertEqual(self.request("geometry", **size)["data"], size)
        self.assertEqual(self.request("geometry")["data"], size)
        path = Path(self.env["XDG_CONFIG_HOME"]) / "mntg/settings-window.json"
        self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
        for fields in ({"width": 100}, {"width": True, "height": 80}, {"width": 100, "height": 0}):
            self.assertEqual(self.request("geometry", **fields), {"ok": False})
        self.assertEqual(json.loads(path.read_text()), size)
        path.write_text("incompleto")
        self.assertEqual(self.request("geometry")["data"], {"width": 960, "height": 660})

    def test_texture_persists_and_rejects_invalid_level(self):
        self.assertEqual(self.request("texture")["data"]["level"], "normal")
        self.assertEqual(self.request("texture", level="vivid")["data"]["level"], "vivid")
        self.assertEqual(self.request("texture", level=["subtle"]), {"ok": False})
        self.assertEqual(self.request("texture")["data"]["level"], "vivid")
        path = Path(self.env["XDG_CONFIG_HOME"]) / "mntg/texture.json"
        self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
        path.write_text("dañado")
        self.assertEqual(self.request("texture")["data"]["level"], "normal")


    def test_metrics_actions(self):
        self.assertEqual(self.request("performance")["data"],
                         {"available": False, "sample": None, "processes": []})
        self.assertEqual(self.request("storage")["data"], {"available": False})
        fake_sample = {"cpu_percent": 12.5, "ram": {"percent": 40.0}}
        with (patch.object(settings_info.performance, "Sampler") as sampler,
              patch.object(settings_info.performance, "processes", return_value=[{"pid": 1, "name": "init", "rss_bytes": 10}]),
              patch.object(settings_info.time, "sleep") as sleep):
            sampler.return_value.sample.side_effect = [fake_sample, fake_sample]
            data = settings_info.handle({"action": "performance", "interface": "eth0"}, {})
            sampler.return_value.select_interface.assert_called_once_with("eth0")
        self.assertTrue(data["available"])
        self.assertEqual(data["sample"], fake_sample)
        self.assertEqual(data["processes"][0]["name"], "init")
        sleep.assert_called_once_with(0.15)
        with patch.object(settings_info.storage, "inventory", return_value={"disks": [], "filesystems": [], "summary": {}}):
            data = settings_info.handle({"action": "storage"}, {})
        self.assertTrue(data["available"])
        self.assertEqual(data["summary"], {})
        with patch.object(settings_info.storage, "inventory", side_effect=OSError("sin lsblk")):
            self.assertEqual(settings_info.handle({"action": "storage"}, {}), {"available": False})


class SettingsSourcesTest(unittest.TestCase):
    def test_capture_preferences_persist_and_respect_environment(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            env = {"MNTG_TEST": "1", "HOME": tmp, "XDG_CONFIG_HOME": str(root / "config"),
                   "MNTG_RECORD_DIR": str(root / "videos"), "MNTG_RECORD_DIR_DEFAULT": str(root / "videos")}

            def request(**fields):
                return settings_info.handle(dict(action="captures", **fields), env)

            self.assertTrue(request()["captures"]["save"])
            self.assertFalse(request(key="save", value=False)["captures"]["save"])
            state = request(key="recordDir", value="~/grabado")["captures"]
            self.assertEqual(state["recordResolved"], str(root / "grabado"))
            self.assertTrue((root / "grabado").is_dir())
            self.assertFalse(state["recordLocked"])
            self.assertIn("error", request(key="screenshotDir", value="relativa"))
            (root / "archivo").write_text("x")
            self.assertIn("error", request(key="screenshotDir", value=str(root / "archivo")))
            env.update(MNTG_SCREENSHOT_DIR="/srv/fotos", MNTG_RECORD_DIR="/srv/videos")
            state = request()["captures"]
            self.assertEqual((state["screenshotResolved"], state["recordResolved"]), ("/srv/fotos", "/srv/videos"))
            self.assertTrue(state["screenshotLocked"] and state["recordLocked"])
            with self.assertRaises(ValueError):
                request(key="save", value="no")

    def test_texture_uses_durable_lab_path(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            path = root / "preferences" / "texture.json"
            env = {"MNTG_LAB": "1", "MNTG_TEXTURE_PREFS": str(path), "XDG_CONFIG_HOME": str(root / "first")}
            self.assertEqual(settings_info.handle({"action": "texture", "level": "subtle"}, env)["level"], "subtle")
            env["XDG_CONFIG_HOME"] = str(root / "second")
            self.assertEqual(settings_info.handle({"action": "texture"}, env)["level"], "subtle")
            self.assertFalse((root / "first").exists())

    def test_private_shortcut_checks_conflicts_reloads_and_can_restore(self):
        with tempfile.TemporaryDirectory() as tmp:
            config = Path(tmp) / "mntg" / "hypr" / "hyprland.lua"
            config.parent.mkdir(parents=True)
            config.touch()
            path = Path(tmp) / "preferences" / "shortcuts.tsv"
            env = {"MNTG_LAB": "1", "MNTG_SHELL": "simulado", "XDG_CONFIG_HOME": tmp, "MNTG_SHORTCUT_PREFS": str(path),
                   "HYPRLAND_CONFIG": str(config), "HYPRLAND_INSTANCE_SIGNATURE": "simulada"}
            request = {"action": "shortcut", "default": "SUPER + I"}
            original_command = settings_info._command
            reload_result = "ok\n"

            def run(run_env, executable, *args, **kwargs):
                if executable == "/usr/bin/lua":
                    return original_command(run_env, executable, *args, **kwargs)
                self.assertEqual((executable, *args), ("/usr/bin/hyprctl", "reload"))
                return reload_result

            with (patch.object(settings_info, "_command", side_effect=run),
                  patch.object(settings_info, "_display_transaction", return_value="Sin prueba")):
                def change(key=None):
                    return settings_info.handle(request if key is None else dict(request, key=key), env)

                self.assertIn("Cerrar ventana", change("SUPER + Q")["error"])
                self.assertIn("Cambiar de decena", change("SUPER + CTRL + 2")["error"])
                self.assertFalse(path.exists())
                self.assertEqual(change("CTRL + ALT + Y"), {"ok": True})
                self.assertEqual(path.read_text(), "SUPER + I\tCTRL + ALT + Y\n")
                self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
                inspected = settings_info._shortcuts(env)
                changed = next(row for row in inspected if row.get("default") == "SUPER + I")
                self.assertEqual(changed["title"], "CTRL + ALT + Y")
                # El módulo real consume el mismo archivo de datos al recargar.
                configured = original_command(env, "/usr/bin/lua", "-", "keybinds",
                                              stdin=settings_info.INPUT_LUA, cwd=settings_info.HYPR_DIR)
                self.assertIn("bind\tCTRL + ALT + Y\tsettings", configured)
                self.assertNotIn("bind\tSUPER + I\tsettings", configured)
                self.assertIn("Abrir Ajustes", settings_info.handle(
                    dict(request, default="SUPER + V", key="ALT + CTRL + Y"), env)["error"])
                reload_result = ""
                self.assertIn("anterior", change("CTRL + ALT + K")["error"])
                self.assertEqual(path.read_text(), "SUPER + I\tCTRL + ALT + Y\n")
                reload_result = "ok\n"
                self.assertEqual(change(), {"ok": True})
                self.assertEqual(path.read_bytes(), b"")

                def move(default, key=None):
                    fields = {"action": "shortcut", "default": default}
                    return settings_info.handle(fields if key is None else dict(fields, key=key), env)

                # F12 y SUPER + Tab no cumplen la regla general, pero se pueden mover y recuperar.
                self.assertEqual(move("F12", "F9"), {"ok": True})
                self.assertEqual(move("SUPER + TAB", "CTRL + ALT + U"), {"ok": True})
                self.assertIn("Usa Ctrl", move("SUPER + I", "F8")["error"])
                self.assertEqual(move("SUPER + TAB", "SUPER + TAB"), {"ok": True})
                self.assertEqual(path.read_text(), "F12\tF9\n")
                self.assertEqual(move("F12"), {"ok": True})
                self.assertEqual(path.read_bytes(), b"")
                move("F12", "F9")
                move("SUPER + ALT + O", "CTRL + ALT + O")
                reload_result = ""
                restore = {"action": "shortcut", "all": True}
                self.assertIn("anterior", settings_info.handle(restore, env)["error"])
                self.assertEqual(path.read_text(), "F12\tF9\nSUPER + ALT + O\tCTRL + ALT + O\n")
                reload_result = "ok\n"
                self.assertEqual(settings_info.handle(restore, env), {"ok": True})
                self.assertEqual(path.read_bytes(), b"")
            self.assertIn("privada", settings_info.handle(request, {})["error"])

    def test_test_mode_does_not_contact_host(self):
        actual_command = settings_info._command

        def safe_command(env, executable, *args, **kwargs):
            self.assertEqual(executable, "/usr/bin/lua")
            return actual_command(env, executable, *args, **kwargs)

        with (patch.dict(settings_info.os.environ, {"MNTG_TEST": "1"}, clear=True),
              patch.object(settings_info, "_command", side_effect=safe_command),
              patch.object(settings_info.display, "Client", side_effect=AssertionError("IPC")),
              patch.object(settings_info.performance, "battery_info", side_effect=AssertionError("sysfs")),
              patch.object(settings_info.clipboard, "preferences", side_effect=AssertionError("Clipboard")),
              patch.object(settings_info.launcher, "load_preferences", side_effect=AssertionError("Launcher"))):
            for page in settings_info.PAGES:
                result = pickers.respond(json.dumps(dict(kind="settings", action="info", page=page)),
                                         env={"HYPRLAND_INSTANCE_SIGNATURE": "fuera", "DBUS_SESSION_BUS_ADDRESS": "fuera"})
                self.assertTrue(result["ok"], page)

    def test_profiles_omit_uuid_and_device(self):
        with patch("settings_info.subprocess.run") as run:
            run.return_value.stdout = "Oficina:private-id:vpn:tun0:yes\n"
            rows = settings_info._profiles({})
        self.assertEqual(rows, [{"title":"Oficina", "value":"VPN", "detail":"Conectada"}])

    def test_tool_allowlist_and_isolation(self):
        with patch("settings_info.subprocess.Popen") as run:
            self.assertEqual(settings_info.handle({"action":"tool","name":"audio"}, {"MNTG_TEST":"1"}), {"opened":False})
            with self.assertRaises(ValueError):
                settings_info.handle({"action":"tool","name":"network"}, {})
            with self.assertRaises(KeyError):
                settings_info.handle({"action":"tool","name":"other"}, {})
            run.assert_not_called()

    def test_displays_only_emit_public_fields(self):
        monitor = dict(name="eDP-1", width=1920, height=1200, refreshRate=120, scale=1.25,
                       x=0, y=0, transform=3, serial="serial-privado",
                       activeWorkspace={"name": "espacio-privado"})
        with patch.object(settings_info, "_hypr", return_value=[monitor]) as query:
            rows = settings_info.handle({"action": "info", "page": "displays"}, {})["rows"]
        query.assert_called_once_with({}, "monitors")
        self.assertEqual(rows, [{"title": "eDP-1", "value": "1920 × 1200 · 120 Hz",
                                 "detail": "Escala 1.25× · Posición 0, 0 · Giro 270°"}])

    def test_services_request_only_status(self):
        with (patch.object(settings_info, "_command", return_value="LoadState=loaded\nActiveState=failed\nResult=timeout\n") as run,
              patch.object(settings_info.display, "Client") as client):
            session = client.return_value.__enter__.return_value
            session.status.return_value = {"daemon": {"preview": {"transaction_id": "privado"}}}
            rows = settings_info.handle({"action": "info", "page": "services"}, {})["rows"]
        self.assertEqual(rows[0], {"title": "hyprmoncfgd", "value": "Falló", "detail": "Error reciente: timeout"})
        self.assertEqual(rows[1]["value"], "En prueba")
        self.assertEqual([call.args[3] for call in run.call_args_list], ["show", "show"])
        session.status.assert_called_once_with()

    def test_autostart_respects_user_override_and_never_emits_commands(self):
        with tempfile.TemporaryDirectory() as tmp:
            user = Path(tmp) / "config/autostart"
            external = Path(tmp) / "externo/autostart"
            user.mkdir(parents=True)
            external.mkdir(parents=True)
            for base, filename, fields in (
                (user, "a.desktop", "Hidden=true\n"),
                (external, "a.desktop", "Name=Entrada suprimida\n"),
                (external, "b.desktop", "Name=Herramienta\nExec=privado\nOnlyShowIn=Hyprland;\n"),
                (external, "c.desktop", "Name=Otro escritorio\nNotShowIn=Hyprland;\n"),
            ):
                (base / filename).write_text("[Desktop Entry]\nType=Application\n" + fields, encoding="utf-8")
            rows = settings_info._autostart({"XDG_CONFIG_HOME": str(user.parent),
                                             "XDG_CONFIG_DIRS": str(external.parent),
                                             "XDG_CURRENT_DESKTOP": "Hyprland"})
        self.assertEqual(rows, [{"title": "Herramienta", "value": "Autoinicio XDG del sistema"}])
