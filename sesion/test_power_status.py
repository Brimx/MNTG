from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from adapters.power_status import handle, observe


class ProfileTest(unittest.TestCase):
    def setUp(self):
        self.sysfs = Path(self.enterContext(TemporaryDirectory()))
        self.write("class/dmi/id/board_name", "S5406SA")
        self.write("class/power_supply/ADP0/type", "Mains")
        self.write("kernel/sched_ext/root/ops", "lavd_1.1.5")
        self.profile = "power-saver"
        self.asus = "Quiet"
        self.mode = "PowerSave"

    def write(self, name, value):
        path = self.sysfs / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(value)

    def run_read(self, args):
        return {("/usr/bin/powerprofilesctl", "get"): self.profile,
                ("/usr/bin/asusctl", "profile", "get"): f"Active profile: {self.asus}\nAC profile Performance",
                ("/usr/bin/scxctl", "get"): f"running Lavd in {self.mode} mode"}[tuple(args)]

    def sample(self, ac, turbo, epp):
        self.write("class/power_supply/ADP0/online", str(ac))
        self.write("devices/system/cpu/intel_pstate/no_turbo", str(1-turbo))
        self.write("firmware/acpi/platform_profile", self.asus.lower())
        for index, level in enumerate(epp):
            self.write(f"devices/system/cpu/cpufreq/policy{index}/energy_performance_preference", level)
        return observe(self.profile, self.sysfs, self.run_read)

    def test_saver_on_battery_and_ac(self):
        for ac in (0, 1):
            self.assertEqual(self.sample(ac, ac, ["power"])["issues"], [])

    def test_balanced_and_performance(self):
        self.profile, self.asus, self.mode = "balanced", "Balanced", "Auto"
        self.assertEqual(self.sample(0, 1, ["balance_power"])["issues"], [])
        self.profile, self.asus, self.mode = "performance", "Performance", "Gaming"
        self.assertEqual(self.sample(1, 1, ["performance"])["issues"], [])

    def test_drift_and_missing_readings(self):
        self.mode = "Gaming"
        self.assertEqual(self.sample(0, 1, ["power","balance_power"])["issues"], ["EPP","Turbo","LAVD"])
        def offline(args):
            raise FileNotFoundError
        state = observe("balanced", self.sysfs, offline)
        self.assertEqual(set(state["issues"]), {"PPD","Firmware","ASUS","EPP","LAVD"})

    def test_no_writes(self):
        with self.assertRaises(ValueError):
            handle({"action":"set","target":"performance"})
