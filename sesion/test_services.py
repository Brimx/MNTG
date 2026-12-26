from contextlib import ExitStack
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import cycle
import services
import supervisor


class Services(unittest.TestCase):
    def test_native_requires_a_binary_that_starts(self):
        self.addCleanup(services._starts.cache_clear)
        with tempfile.TemporaryDirectory() as folder:
            for name, content, expected in (("ok", "#!/bin/sh\nexit 0\n", True),
                                            ("roto", "#!/bin/sh\nexit 1\n", False),
                                            ("ajeno", "\x7fELFotro", False)):
                fake = Path(folder) / name
                fake.write_text(content)
                fake.chmod(0o755)
                with self.subTest(name), patch.object(services, "DAEMON", fake):
                    self.assertIs(services.native(), expected)

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.env = supervisor.environment(self.root)

    def test_private_activation(self):
        with ExitStack() as stack:
            def watch(argv, env):
                return stack.enter_context(cycle.child(argv, env))
            proc, env = services.bus(watch, self.env)
            env.update(WAYLAND_DISPLAY="wayland-7", HYPRLAND_INSTANCE_SIGNATURE="test")
            services.configure(env)
            result = subprocess.check_output([
                "/usr/bin/busctl", "--address=" + env["DBUS_SESSION_BUS_ADDRESS"], "call",
                "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                "ListActivatableNames"], env=env, timeout=4, text=True)
            for name in ("org.freedesktop.secrets", "org.freedesktop.portal.Desktop",
                         "org.freedesktop.impl.portal.desktop.hyprland",
                         "org.freedesktop.impl.portal.desktop.gtk"):
                self.assertIn(name, result)
            self.assertIn("FileChooser=gtk", (self.root / ".config/xdg-desktop-portal/hyprland-portals.conf").read_text())
        self.assertIsNotNone(proc.poll())

    def test_foreign_bus(self):
        with patch("subprocess.run") as run, self.assertRaises(RuntimeError):
            services.configure(dict(self.env, DBUS_SESSION_BUS_ADDRESS="unix:path=/foreign"))
        run.assert_not_called()

    def test_agents(self):
        existing = {Path(p).name for p in (services.POLKIT, services.MPRIS)}
        # En laboratorio el bus es privado: no reutilizar agentes de otro bus.
        with patch.object(services, "running", return_value=existing):
            names = {Path(cmd[0]).name for cmd in services.optional(self.env)}
            self.assertEqual(names & existing, existing)
        daily = {key: value for key, value in self.env.items() if key != "MNTG_LAB"}
        for live in (set(), existing):
            with patch.object(services, "running", return_value=live):
                names = {Path(cmd[0]).name for cmd in services.optional(daily)}
                self.assertEqual(names & existing, existing - live)

    def test_gestures_require_visible_tty(self):
        def gestures(env):
            return [cmd[-1] for cmd in services.optional(env) if cmd[-1].endswith("gestures.py")
                    or cmd[-1] == "gestures"]

        env = dict(self.env, MNTG_TTY="tty1")
        for native, expected in ((True, "gestures"), (False, str(services.GESTOS))):
            with patch.object(services, "native", return_value=native):
                self.assertEqual(gestures(self.env), [])
                self.assertEqual(gestures(env), [expected])

    def test_shared_helpers_skip_duplicate_systemd_units_in_daily_session(self):
        has_daemon = services.DAEMON.is_file() and os.access(services.DAEMON, os.X_OK)

        def helper(cmds, script, mode):
            return any(
                (cmd[0].endswith("mntg-daemon") and mode in cmd) or cmd[-1].endswith(script)
                for cmd in cmds
            )

        # En laboratorio siempre se ofrecen los auxiliares privados.
        lab_cmds = list(services.optional(self.env))
        self.assertTrue(helper(lab_cmds, "monitor_watch.py", "monitor-watch"))
        self.assertTrue(helper(lab_cmds, "audio_inhibit.py", "audio-inhibit"))
        if has_daemon:
            self.assertTrue(any(cmd[0].endswith("mntg-daemon") for cmd in lab_cmds))

        # En sesión diaria, si ya existen unidades systemd --user activas, no se duplican.
        daily = {key: value for key, value in self.env.items() if key != "MNTG_LAB"}
        with (patch.object(services, "running", return_value=set()),
              patch.object(services, "active_user_units", side_effect=lambda units: set(units))):
            daily_cmds = list(services.optional(daily))
        self.assertFalse(helper(daily_cmds, "monitor_watch.py", "monitor-watch"))
        self.assertFalse(helper(daily_cmds, "audio_inhibit.py", "audio-inhibit"))

        with (patch.object(services, "running", return_value=set()),
              patch.object(services, "active_user_units", return_value=set())):
            daily_cmds = list(services.optional(daily))
        self.assertTrue(helper(daily_cmds, "monitor_watch.py", "monitor-watch"))
        self.assertTrue(helper(daily_cmds, "audio_inhibit.py", "audio-inhibit"))

    def test_default_without_profiles(self):
        with patch("subprocess.run") as run:
            cycle.stage(self.env, supervisor.CONFIG, None)
        run.assert_not_called()
        self.assertNotIn("MNTG_PROFILES", self.env)
        self.assertNotIn("HYPRMONCFG_MONITORS_CONF", self.env)
        supervisor.verify(self.env)
