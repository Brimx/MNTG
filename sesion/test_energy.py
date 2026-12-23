import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, call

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
            env = {"XDG_RUNTIME_DIR": tmp, "XDG_CONFIG_HOME": str(config)}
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
            self.assertIn("module = hyprlock", (folder / "hyprlock.conf").read_text())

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
