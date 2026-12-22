from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import Mock

from adapters import charge


class CargaTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        dmi = self.root / "class/dmi/id"
        dmi.mkdir(parents=True)
        (dmi / "board_vendor").write_text("ASUSTeK COMPUTER INC.\n")
        self.board = dmi / "board_name"
        self.board.write_text("S5406SA\n")
        bat = self.root / "class/power_supply/BAT0"
        bat.mkdir(parents=True)
        (bat / "type").write_text("Battery\n")
        self.threshold = bat / "charge_control_end_threshold"
        self.threshold.write_text("80\n")
        self.asusctl = self.root / "asusctl"
        self.asusctl.touch()
        self.asusctl.chmod(0o700)
        self.run = Mock()
        self.pause = Mock()

    def apply(self, value):
        return charge.apply_limit(value, sysfs=self.root, asusctl=self.asusctl,
                                 run=self.run, pause=self.pause)

    def test_status_reads_threshold_and_checks_cli(self):
        self.assertEqual(charge.status(self.root, self.asusctl),
                         {"available": True, "limit": 80, "message": ""})
        self.asusctl.unlink()
        self.assertFalse(self.apply(100)[1])
        self.run.assert_not_called()

    def test_unknown_board_disables_control(self):
        self.board.write_text("S5506SA\n")
        state, success = self.apply(100)
        self.assertFalse(success)
        self.assertEqual(state["limit"], -1)
        self.run.assert_not_called()

    def test_bounds_and_noop_avoid_command(self):
        for value in (19, 101, 20.5, "80", True):
            with self.subTest(value=value):
                self.assertFalse(self.apply(value)[1])
        self.assertTrue(self.apply(80)[1])
        self.run.assert_not_called()

    def test_explicit_apply_requires_observed_value(self):
        self.pause.side_effect = lambda _: self.threshold.write_text("100\n")
        state, success = self.apply(100)
        self.assertTrue(success)
        self.assertEqual(state["limit"], 100)
        self.run.assert_called_once_with([str(self.asusctl), "battery", "limit", "100"],
                                         check=True, timeout=5, capture_output=True)

    def test_cli_success_without_effect_is_reported(self):
        state, success = self.apply(100)
        self.assertFalse(success)
        self.assertEqual(state["limit"], 80)
        self.assertIn("no confirmó", state["message"])

    def test_cli_failure_returns_current_observation(self):
        self.run.side_effect = subprocess.CalledProcessError(1, ["asusctl"])
        state, success = self.apply(20)
        self.assertFalse(success)
        self.assertEqual(state["limit"], 80)
        self.assertIn("rechazó", state["message"])

    def test_disappearing_threshold_disables_control(self):
        self.run.side_effect = lambda *args, **kwargs: self.threshold.unlink()
        state, success = self.apply(20)
        self.assertFalse(success)
        self.assertFalse(state["available"])
        self.assertEqual(state["limit"], -1)


if __name__ == "__main__":
    unittest.main()
