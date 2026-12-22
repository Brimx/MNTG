import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import supervisor as s
from fingerprint import snapshot


def local_tty(*args):
    if args[0] == "systemctl":
        return "inactive"
    return {"Sessions": "1 2", "TTY": "tty1", "Type": "unspecified" if args[2] == "1" else "tty",
            "User": str(os.getuid()), "Remote": "no", "Active": "yes"}[args[-2]]


def sddm_session(*args):
    if args[0] == "systemctl":
        return "inactive"
    prop = args[-2]
    if prop == "Sessions":
        return "3"
    if prop == "Id":
        return "3"
    if prop == "Type":
        return "wayland" if args[2] == "self" else "tty"
    return {"TTY": "tty1", "User": str(os.getuid()), "Remote": "no", "Active": "yes",
            "Service": "sddm"}[prop]


class Isolation(unittest.TestCase):
    def test_lock(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            with s.exclusive(root):
                with self.assertRaises(BlockingIOError), s.exclusive(root):
                    self.fail("Segunda instancia admitida")
            with s.exclusive(root):
                pass

    @patch.dict(os.environ, {}, clear=True)
    def test_admission(self):
        with patch.object(s, "query", local_tty):
            s.admit()
        for prop, value in (("Type", "x11"), ("Type", "wayland"), ("Active", "no"),
                            ("Remote", "yes"), ("Sessions", ""), ("ActiveState", "active")):
            with self.subTest(prop=prop, value=value), patch.object(
                s, "query", lambda *args: value if args[-2] == prop else local_tty(*args)
            ), self.assertRaises(RuntimeError):
                s.admit()
        with patch.object(s, "query", side_effect=subprocess.TimeoutExpired("loginctl", 5)):
            with self.assertRaises(subprocess.TimeoutExpired):
                s.admit()

    @patch.dict(os.environ, {}, clear=True)
    def test_sddm_admission(self):
        with patch.object(s, "query", sddm_session), patch.object(s, "parent_name", return_value="sddm-helper"):
            s.admit(True)
        with patch.object(s, "query", sddm_session), patch.object(s, "parent_name", return_value="foot"), \
                self.assertRaises(RuntimeError):
            s.admit(True)
        for env in ({"WAYLAND_DISPLAY": "wayland-1"}, {"HYPRLAND_INSTANCE_SIGNATURE": "x"}):
            with patch.dict(os.environ, env, clear=True), patch.object(s, "query", sddm_session), \
                    patch.object(s, "parent_name", return_value="sddm-helper"), self.assertRaises(RuntimeError):
                s.admit(True)
        for prop, value in (("Type", "tty"), ("Service", "other"), ("Active", "no"), ("Remote", "yes")):
            def overridden(*args, prop=prop, value=value):
                if args[-2] == prop and args[2] == "self":
                    return value
                return sddm_session(*args)
            with patch.object(s, "query", overridden), patch.object(s, "parent_name", return_value="sddm-helper"), \
                    self.assertRaises(RuntimeError):
                s.admit(True)
        def other_session(*args):
            if args[-2] == "Sessions":
                return "3 4"
            if args[-2] == "Type" and args[2] == "4":
                return "wayland"
            return sddm_session(*args)
        with patch.object(s, "query", other_session), \
                patch.object(s, "parent_name", return_value="sddm-helper"), self.assertRaises(RuntimeError):
            s.admit(True)

    def test_environment(self):
        with tempfile.TemporaryDirectory() as tmp:
            env = s.environment(Path(tmp))
            for key in ("DISPLAY", "WAYLAND_DISPLAY", "DBUS_SESSION_BUS_ADDRESS", "GTK_THEME",
                        "QT_QPA_PLATFORMTHEME", "FONTCONFIG_FILE", "LUA_PATH"):
                self.assertNotIn(key, env)
            for key in ("HOME", "XDG_RUNTIME_DIR", "XDG_CONFIG_HOME", "XDG_DATA_HOME",
                        "XDG_STATE_HOME", "XDG_CACHE_HOME"):
                self.assertTrue(Path(env[key]).is_relative_to(tmp))

    def test_session_shares_host_environment(self):
        host = {"HOME": "/home/prueba", "XDG_RUNTIME_DIR": "/run/user/1000",
                "XDG_CONFIG_HOME": "/home/prueba/.config", "PATH": "/usr/bin",
                "WAYLAND_DISPLAY": "wayland-viejo", "HYPRLAND_INSTANCE_SIGNATURE": "vieja",
                "MNTG_LAB": "1", "EDITOR": "nano"}
        with patch.dict(os.environ, host, clear=True):
            env = s.environment()
        self.assertEqual(env["HOME"], "/home/prueba")
        self.assertEqual(env["XDG_RUNTIME_DIR"], "/run/user/1000")
        self.assertEqual(env["XDG_CONFIG_HOME"], "/home/prueba/.config")
        self.assertEqual(env["EDITOR"], "nano")
        for key in ("WAYLAND_DISPLAY", "HYPRLAND_INSTANCE_SIGNATURE", "MNTG_LAB"):
            self.assertNotIn(key, env)

    def test_lab_cleanup(self):
        with tempfile.TemporaryDirectory() as tmp, patch.dict(
            os.environ, {"XDG_RUNTIME_DIR": tmp}, clear=True
        ), patch("sys.argv", ["supervisor.py", "lab"]), patch.object(
            s, "query", local_tty
        ), patch.object(s, "prepare"), patch.object(s, "stage"), patch.object(s, "verify"), patch.object(s, "launch") as launch:
            launch.return_value = 23
            self.assertEqual(s.main(), 23)
            self.assertFalse(Path(launch.call_args.args[0]["HOME"]).exists())
            launch.side_effect = OSError("fallo simulado")
            with self.assertRaises(OSError):
                s.main()
            self.assertFalse(Path(launch.call_args.args[0]["HOME"]).exists())

    def test_lab_profiles_uses_private_copy(self):
        with tempfile.TemporaryDirectory() as tmp, patch.dict(
            os.environ, {"XDG_RUNTIME_DIR": tmp}, clear=True
        ), patch("sys.argv", ["supervisor.py", "lab", "--profiles"]), patch.object(
            s, "query", local_tty
        ), patch.object(s, "user_config", return_value=Path("/home/test/.config")), patch.object(
            s, "prepare"
        ) as prepare, patch.object(s, "stage"), patch.object(s, "verify"), patch.object(s, "launch") as launch:
            launch.return_value = 0
            self.assertEqual(s.main(), 0)
            env = launch.call_args.args[0]
            destination = Path(env["XDG_CONFIG_HOME"]) / "mntg" / "hyprmoncfg"
            prepare.assert_called_once_with(Path("/home/test/.config/hyprmoncfg"), destination)
            self.assertEqual(s.stage.call_args.args[2], destination)

    def test_check_profiles_validates_a_copy(self):
        with tempfile.TemporaryDirectory(), patch.dict(
            os.environ, {}, clear=True
        ), patch("sys.argv", ["supervisor.py", "check", "--profiles"]), patch.object(
            s, "user_config", return_value=Path("/home/test/.config")
        ), patch.object(s, "prepare") as prepare, patch.object(s, "stage") as stage, patch.object(s, "verify"):
            self.assertEqual(s.main(), 0)
            env = stage.call_args.args[0]
            destination = Path(env["XDG_CONFIG_HOME"]) / "mntg" / "hyprmoncfg"
            prepare.assert_called_once_with(Path("/home/test/.config/hyprmoncfg"), destination)
            self.assertEqual(stage.call_args.args[2], destination)

    def test_hyprland(self):
        before = snapshot()
        with tempfile.TemporaryDirectory() as tmp:
            env = s.environment(Path(tmp))
            s.verify(env)
            bad = Path(tmp) / "invalid.lua"
            bad.write_text("this is invalid Lua !!!")
            with patch.object(s, "CONFIG", bad), self.assertRaises(RuntimeError):
                s.verify(env)
        after = snapshot()
        self.assertEqual([k for k in before.keys() | after.keys() if before.get(k) != after.get(k)], [])


if __name__ == "__main__":
    unittest.main()
