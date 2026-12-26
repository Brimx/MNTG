import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, call, patch

import energy


class PolicyTest(unittest.TestCase):
    def setUp(self):
        self.clock = Mock(return_value=10)
        self.saver = Mock(cookie=None)
        self.saver.locked.return_value = False
        self.saver.inhibit.side_effect = lambda wanted: setattr(self.saver, "cookie", 7 if wanted else None)
        self.lock = Mock()
        self.dpms = Mock()
        self.login = Mock(return_value='s "yes"')
        self.policy = energy.Policy(self.saver, self.lock, self.dpms, self.login,
                                     self.clock, lambda: 1000)

    def test_awake_default_is_indefinite(self):
        self.policy.action("awake")
        self.assertTrue(self.policy.status()["awake"])
        self.assertIsNone(self.policy.status()["awake_until"])
        self.policy.action("awake")
        self.assertFalse(self.policy.status()["awake"])

    def test_awake_expires_and_audio_remains(self):
        self.policy.action("awake", "30m")
        self.assertEqual(self.policy.status()["awake_until"], 2800)
        self.policy.audio = True
        self.clock.return_value = 1810
        self.policy.tick()
        self.assertFalse(self.policy.status()["awake"])
        self.assertTrue(self.policy.status()["audio"])
        self.policy.audio = False
        self.policy.apply()
        self.assertIsNone(self.saver.cookie)

    def test_manual_lock_preempts_awake_but_keeps_audio(self):
        self.policy.action("awake", "until")
        self.policy.audio = True
        for action in energy.IDLE_ACTIONS:
            self.policy.action(action)
        self.lock.assert_not_called()
        self.dpms.assert_not_called()
        self.policy.action("lock")
        self.lock.assert_called_once_with()
        self.assertFalse(self.policy.status()["awake"])
        self.assertTrue(self.policy.status()["audio"])

    def test_locker_process_is_not_confirmation(self):
        self.policy.action("lock-suspend")
        self.policy.tick()
        self.login.assert_not_called()
        self.clock.return_value = 14
        with self.assertRaisesRegex(RuntimeError, "no confirmó"):
            self.policy.tick()
        self.login.assert_not_called()

    def test_rechecks_compositor_before_suspension(self):
        self.policy.action("lock-suspend")
        self.saver.locked.side_effect = [True, False]
        with self.assertRaisesRegex(RuntimeError, "No hay bloqueo"):
            self.policy.tick()
        self.login.assert_called_once_with("CanSuspend")

    def test_suspend_accepts_challenge_only_manually(self):
        self.saver.locked.return_value = True
        self.login.return_value = 's "challenge"'
        self.policy.action("idle-suspend")
        with self.assertRaisesRegex(RuntimeError, "autorización"):
            self.policy.tick()
        self.login.assert_called_once_with("CanSuspend")
        self.login.reset_mock()
        self.policy.action("lock-suspend")
        self.policy.tick()
        self.assertEqual(self.login.call_args_list, [
            call("CanSuspend"), call("SuspendWithFlags", "t", "1", interactive=True)])

    def test_resume_cancels_unconfirmed_suspend_and_restores_displays(self):
        self.policy.action("idle-suspend")
        self.policy.action("resume")
        self.saver.locked.return_value = True
        self.policy.tick()
        self.dpms.assert_called_once_with(True)
        self.login.assert_not_called()

    def test_unavailable_inhibitor_not_reported_as_applied(self):
        self.saver.inhibit.side_effect = RuntimeError("inhibidor no disponible")
        with self.assertRaisesRegex(RuntimeError, "no disponible"):
            self.policy.action("awake", "1h")
        self.assertFalse(self.policy.status()["awake"])

    def test_invalid_awake_duration_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "desconocida"):
            self.policy.action("awake", "para-siempre")
        self.assertFalse(self.policy.status()["awake"])


class LockTest(unittest.TestCase):
    """hyprlock y el daemon siempre simulados: no se bloquea la sesión real."""
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.env = {"XDG_RUNTIME_DIR": str(self.root), "MNTG_ENERGY_DIR": str(self.root),
                    "HOME": str(self.root)}

    def run_main(self, action):
        with patch.dict(energy.os.environ, self.env, clear=True), \
             patch.object(energy.sys, "argv", ["energy.py", action]), \
             patch.object(energy.sys, "stderr"), patch.object(energy.Locker, "start") as start:
            return energy.main(), start

    def test_lock_without_daemon_locks_directly(self):
        for action in ("lock", "external-lock", "idle-lock"):
            code, start = self.run_main(action)
            self.assertEqual(code, 0)
            start.assert_called_once_with()

    def test_lock_suspend_without_daemon_locks_and_reports(self):
        code, start = self.run_main("lock-suspend")
        self.assertEqual(code, 1)
        start.assert_called_once_with()

    def test_other_actions_without_daemon_do_not_lock(self):
        code, start = self.run_main("status")
        self.assertEqual(code, 1)
        start.assert_not_called()

    def test_locker_that_dies_on_start_is_an_error(self):
        with patch.object(energy, "HYPRLOCK", "/usr/bin/false"), \
             self.assertRaisesRegex(RuntimeError, "al arrancar"):
            energy.Locker(self.root / "hyprlock.conf").start()

    def test_crashed_locker_is_restarted_with_limit(self):
        locker = energy.Locker(self.root / "hyprlock.conf", clock=lambda: 100)
        process = Mock()
        process.wait.side_effect = energy.subprocess.TimeoutExpired("hyprlock", .5)
        with patch.object(energy.subprocess, "Popen", return_value=process) as popen:
            locker.start()
            self.assertTrue(popen.call_args.kwargs["start_new_session"])
            process.poll.return_value = -11
            for _ in range(energy.LOCK_RESTARTS):
                locker.check()
            with self.assertRaisesRegex(RuntimeError, "repetidamente"):
                locker.check()
            self.assertEqual(popen.call_count, 1 + energy.LOCK_RESTARTS)

    def test_unlock_does_not_restart_locker(self):
        locker = energy.Locker(self.root / "hyprlock.conf")
        locker.process = Mock(**{"poll.return_value": 0})
        with patch.object(energy.subprocess, "Popen") as popen:
            locker.check()
            locker.check()
        popen.assert_not_called()


class LockStyleTest(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.env = {"HOME": str(self.root), "XDG_CONFIG_HOME": str(self.root / "config"),
                    "MNTG_WALLPAPERS": str(self.root / "walls"),
                    "MNTG_APPEARANCE_STATE": str(self.root / "appearance.json")}

    def test_without_wallpaper_or_manifest_uses_plain_colour(self):
        config = energy.lock_config(self.env)
        self.assertNotIn("path =", config)
        self.assertIn("color = rgb(121316)", config)
        for expected in ("$TIME", "Stack Sans Notch", "rgb(b33625)", "rgb(e9e2d0)", "lock-date",
                         "Bloq Mayús", "$LAYOUT", "fail_text = $FAIL · intentos: $ATTEMPTS"):
            self.assertIn(expected, config)

    def test_current_wallpaper_and_palette_are_escaped_for_hyprlang(self):
        import appearance
        wall = self.root / "Cañón #1.png"
        wall.write_bytes(b"imagen")
        appearance.commit(appearance.derive_theme("cc3366"), env=self.env,
                          metadata={"path": str(wall)})
        theme = appearance.load_manifest(self.env)["theme"]
        config = energy.lock_config(self.env)
        self.assertIn(f"path = {self.root}/Cañón ##1.png", config)
        self.assertIn(f"outer_color = rgb({theme['primary'].lstrip('#')})", config)

    def test_damaged_manifest_still_writes_a_config(self):
        (self.root / "appearance.json").write_text("{roto")
        with patch.object(energy.sys, "stderr"):
            energy.write_lock_config(self.root, self.env)
        self.assertIn("input-field", (self.root / "hyprlock.conf").read_text())

    def test_config_is_refreshed_before_each_start(self):
        order = Mock()
        order.popen.return_value.wait.side_effect = energy.subprocess.TimeoutExpired("hyprlock", .5)
        locker = energy.Locker(self.root / "hyprlock.conf", prepare=order.prepare)
        with patch.object(energy.subprocess, "Popen", order.popen):
            locker.start()
        self.assertEqual([entry[0] for entry in order.mock_calls[:2]], ["prepare", "popen"])

    def test_lock_date_is_spanish_without_system_locale(self):
        self.assertEqual(energy.lock_date(energy.time.struct_time((2026, 12, 25, 0, 0, 0, 4, 359, 0))),
                         "viernes, 25 de diciembre")


class InputsTest(unittest.TestCase):
    def test_screen_saver_rejects_another_owner(self):
        saver = energy.ScreenSaver.__new__(energy.ScreenSaver)
        saver.pid, saver.owner = 12, None
        saver.call = Mock(side_effect=[(":1.3",), (13,)])
        with self.assertRaisesRegex(RuntimeError, "otro proceso"):
            saver.locked()
        self.assertEqual(saver.call.call_count, 2)

    def test_audio_includes_capture_without_window(self):
        source = Mock(side_effect=[json.dumps([{"corked": True}]),
                                   json.dumps([{"corked": False, "mute": False}])])
        self.assertTrue(energy.active_audio(source))
        source.assert_has_calls([call(["pactl", "-f", "json", "list", "sink-inputs"]),
                                 call(["pactl", "-f", "json", "list", "source-outputs"])])

    def test_stage_defaults_off_and_keeps_configs_private(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            config = root / "config"
            config.mkdir()
            env = {"XDG_RUNTIME_DIR": tmp, "XDG_CONFIG_HOME": str(config), "HOME": tmp}
            energy.stage(env)
            self.assertEqual(list(config.iterdir()), [])
            self.assertEqual(list(energy.optional(env)), [])
            env["MNTG_ENERGY"] = "1"
            energy.stage(env)
            folder = Path(env["MNTG_ENERGY_DIR"])
            idle = (folder / "hypridle.conf").read_text()
            for seconds in (180, 210, 300):
                self.assertIn(f"timeout = {seconds}", idle)
            self.assertIn("inhibit_sleep = 3", idle)
            lock = (folder / "hyprlock.conf").read_text()
            self.assertIn("module = hyprlock", lock)
            self.assertIn("fail_text = $FAIL · intentos: $ATTEMPTS", lock)

    def test_battery_diagnostic_reads_separate_charge_and_threshold(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            supply = root / "class/power_supply"
            for name, attrs in {
                "BAT0": {"type": "Battery", "capacity": "75", "charge_control_end_threshold": "80",
                         "voltage_now": "12000000", "current_now": "1000000"},
                "ucsi": {"type": "USB", "online": "1"},
            }.items():
                folder = supply / name
                folder.mkdir(parents=True)
                for attr, value in attrs.items():
                    (folder / attr).write_text(value)
            command = Mock(side_effect=['v s "balanced"', 's "yes"', 's "na"', 's "na"'])
            result = energy.diagnose(root, command)
            self.assertEqual(result["battery"]["percent"], 75)
            self.assertEqual(result["battery"]["threshold_percent"], 80)
            self.assertEqual(result["battery"]["power_now_w"], 12)
            self.assertIsNone(result["battery"]["health_percent"])
            self.assertEqual(result["sources"], [{"name": "ucsi", "type": "USB", "online": 1}])
            self.assertEqual(result["power_profile"], "balanced")
            self.assertEqual(result["sleep"], {"CanSuspend": "yes", "CanHibernate": "na",
                                              "CanSuspendThenHibernate": "na"})
            self.assertEqual(result["idle_policy"],
                             {"lock": 180, "display_off": 210, "suspend": 300,
                              "inhibit_sleep": 3})
            self.assertTrue(all("--auto-start=no" in item.args[0] for item in command.call_args_list))

    def test_hardware_capabilities_are_gated_to_asus_vivobook(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            dmi = root / "class/dmi/id"
            dmi.mkdir(parents=True)
            (dmi / "board_vendor").write_text("ASUSTeK COMPUTER INC.\n")
            (dmi / "board_name").write_text("S5406SA\n")
            bat = root / "class/power_supply/BAT0"
            bat.mkdir(parents=True)
            (bat / "type").write_text("Battery\n")
            (bat / "charge_control_end_threshold").write_text("80\n")
            (root / "class/hwmon/hwmon0").mkdir(parents=True)
            (root / "class/hwmon/hwmon0/name").write_text("asus\n")
            (root / "class/hwmon/hwmon0/fan1_input").write_text("0\n")
            tools = lambda name: "/usr/bin/asusctl" if name == "asusctl" else None
            caps = energy.hardware_capabilities(root, tools)
            self.assertTrue(caps["portable"])
            self.assertTrue(caps["asus_vivobook"])
            self.assertTrue(caps["charge_limit"])
            self.assertTrue(caps["asus_fans"])
            self.assertTrue(caps["asus_rgb"])

            (dmi / "board_vendor").write_text("LENOVO\n")
            (dmi / "board_name").write_text("ThinkPad\n")
            caps = energy.hardware_capabilities(root, tools)
            self.assertTrue(caps["portable"])
            self.assertFalse(caps["asus_vivobook"])
            self.assertFalse(caps["charge_limit"])
            self.assertFalse(caps["asus_fans"])
            self.assertFalse(caps["asus_rgb"])

            (bat / "type").write_text("UPS\n")
            caps = energy.hardware_capabilities(root, tools)
            self.assertFalse(caps["portable"])

    def test_battery_charge_fallback_computes_energy_and_health(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            supply = root / "class/power_supply"
            bat = supply / "BAT0"
            bat.mkdir(parents=True)
            for attr, value in {
                "type": "Battery", "capacity": "75", "charge_control_end_threshold": "80",
                "charge_now": "3000000", "charge_full": "4000000",
                "charge_full_design": "5000000", "voltage_now": "12000000",
                "current_now": "1000000",
            }.items():
                (bat / attr).write_text(value)
            command = Mock(side_effect=['v s "balanced"', 's "yes"', 's "na"', 's "na"'])
            battery = energy.diagnose(root, command)["battery"]
            self.assertAlmostEqual(battery["energy_now_wh"], 36)
            self.assertAlmostEqual(battery["energy_full_wh"], 48)
            self.assertAlmostEqual(battery["energy_full_design_wh"], 60)
            self.assertAlmostEqual(battery["health_percent"], 80)
            self.assertAlmostEqual(battery["power_now_w"], 12)


if __name__ == "__main__":
    unittest.main()
