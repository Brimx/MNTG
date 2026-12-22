from pathlib import Path
import tempfile
import unittest

import performance


class FakeStat:
    f_blocks = 1000
    f_frsize = 4096
    f_bfree = 400
    f_bavail = 350


class RendimientoTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.proc = self.root / "proc"
        self.sysfs = self.root / "sys"
        (self.proc / "net").mkdir(parents=True)
        (self.sysfs / "class/power_supply/BAT0").mkdir(parents=True)
        (self.sysfs / "class/hwmon/hwmon0").mkdir(parents=True)
        (self.sysfs / "class/hwmon/hwmon1").mkdir(parents=True)
        (self.sysfs / "class/drm/card0/device").mkdir(parents=True)
        self.clock_value = 10.0
        self.wall_value = 1000.0
        self.set_cpu(100, 0, 50, 850)
        self.set_net({"lo": (1, 1), "wlan0": (1000, 500)})
        (self.proc / "meminfo").write_text(
            "MemTotal:       16000000 kB\nMemAvailable:    8000000 kB\n")
        (self.proc / "uptime").write_text("12345.50 0.00\n")
        (self.sysfs / "class/hwmon/hwmon0/name").write_text("k10temp\n")
        (self.sysfs / "class/hwmon/hwmon0/temp1_input").write_text("45000\n")
        (self.sysfs / "class/hwmon/hwmon0/temp1_label").write_text("Tctl\n")
        (self.sysfs / "class/hwmon/hwmon1/name").write_text("asus\n")
        (self.sysfs / "class/hwmon/hwmon1/temp2_input").write_text("999999\n")
        (self.sysfs / "class/drm/card0/device/gpu_busy_percent").write_text("37\n")
        bat = self.sysfs / "class/power_supply/BAT0"
        (bat / "type").write_text("Battery\n")
        (bat / "capacity").write_text("61\n")
        (bat / "status").write_text("Discharging\n")
        (bat / "voltage_now").write_text("15000000\n")
        (bat / "current_now").write_text("400000\n")

    def set_cpu(self, user, nice, system, idle):
        (self.proc / "stat").write_text(
            f"cpu  {user} {nice} {system} {idle} 0 0 0 0 0 0\ncpu0 1 2 3 4\n")

    def set_net(self, values):
        lines = ["Inter-|   Receive                                                |  Transmit",
                 " face |bytes    packets errs drop fifo frame compressed multicast|bytes    packets errs drop fifo colls carrier compressed"]
        for name, (rx, tx) in values.items():
            lines.append(f" {name}: {rx} 1 0 0 0 0 0 0 {tx} 1 0 0 0 0 0 0")
        (self.proc / "net/dev").write_text("\n".join(lines) + "\n")

    def make(self):
        return performance.Sampler(
            proc=self.proc, sysfs=self.sysfs,
            clock=lambda: self.clock_value, wall=lambda: self.wall_value,
            statvfs=lambda _mount: FakeStat,
        )

    def test_first_sample_has_no_deltas_but_reads_state(self):
        sampler = self.make()
        sample = sampler.sample()
        self.assertIsNone(sample["cpu_percent"])
        self.assertEqual(sample["ram"]["total_bytes"], 16_384_000_000)
        self.assertEqual(sample["ram"]["percent"], 50.0)
        self.assertEqual(sample["interfaces"], ["lo", "wlan0"])
        self.assertEqual(sample["network"]["interface"], "wlan0")
        self.assertIsNone(sample["network"]["rx_rate"])
        self.assertEqual(sample["network"]["rx_total"], 0)
        self.assertEqual(sample["temperatures"],
                         [{"name": "k10temp", "label": "Tctl", "celsius": 45.0}])
        self.assertEqual(sample["gpu_busy_percent"], 37.0)
        self.assertEqual(sample["battery"]["percent"], 61.0)
        self.assertEqual(sample["battery"]["power_w"], 6.0)
        self.assertEqual(sample["storage_root"]["percent"], 60.0)
        self.assertEqual(sample["uptime_seconds"], 12345.5)

    def test_deltas_cpu_network_and_history(self):
        sampler = self.make()
        sampler.sample()
        self.clock_value = 12.0
        self.wall_value = 1002.0
        self.set_cpu(140, 0, 60, 900)
        self.set_net({"lo": (1, 1), "wlan0": (1800, 700)})
        sample = sampler.sample()
        # delta total 100, delta idle 50 -> 50 %
        self.assertEqual(sample["cpu_percent"], 50.0)
        self.assertEqual(sample["network"]["rx_rate"], 400.0)
        self.assertEqual(sample["network"]["tx_rate"], 100.0)
        self.assertEqual(sample["network"]["rx_total"], 800)
        self.assertEqual(sample["network"]["tx_total"], 200)
        self.assertEqual(len(sampler.history), 2)

    def test_interface_change_resets_totals_and_pause_marks_gap(self):
        sampler = self.make()
        sampler.sample()
        self.clock_value = 11.0
        self.set_net({"lo": (1, 1), "wlan0": (2000, 500), "eth0": (10, 10)})
        sampler.select_interface("eth0")
        sample = sampler.sample()
        self.assertEqual(sample["network"]["interface"], "eth0")
        self.assertIsNone(sample["network"]["rx_rate"])
        self.assertEqual(sample["network"]["rx_total"], 0)
        sampler.pause()
        self.assertIsNone(sampler.sample())
        sampler.resume()
        self.assertTrue(sampler.history[-1]["gap"])
        self.clock_value = 15.0
        self.set_net({"lo": (1, 1), "wlan0": (2000, 500), "eth0": (100, 10)})
        sample = sampler.sample()
        self.assertIsNone(sample["cpu_percent"])
        self.assertIsNone(sample["network"]["rx_rate"])
        self.assertEqual(sample["network"]["rx_total"], 0)
        self.clock_value = 16.0
        self.set_net({"lo": (1, 1), "wlan0": (2000, 500), "eth0": (300, 10)})
        sample = sampler.sample()
        self.assertEqual(sample["network"]["rx_rate"], 200.0)

    def test_absent_sensors_are_none_or_empty_not_zero(self):
        for path in (self.sysfs / "class/hwmon").glob("hwmon*"):
            for child in path.iterdir():
                child.unlink()
            path.rmdir()
        (self.sysfs / "class/drm/card0/device/gpu_busy_percent").unlink()
        for child in (self.sysfs / "class/power_supply/BAT0").iterdir():
            child.unlink()
        (self.sysfs / "class/power_supply/BAT0").rmdir()
        sampler = self.make()
        sample = sampler.sample()
        self.assertEqual(sample["temperatures"], [])
        self.assertIsNone(sample["gpu_busy_percent"])
        self.assertIsNone(sample["battery"])

    def test_memory_fallback_and_invalid_cpu(self):
        (self.proc / "meminfo").write_text(
            "MemTotal: 1000 kB\nMemFree: 200 kB\nBuffers: 100 kB\nCached: 300 kB\n")
        self.assertEqual(performance.memory_info(self.proc)["available_bytes"], 600 * 1024)
        (self.proc / "stat").write_text("cpu sin numeros\n")
        self.assertIsNone(performance.Sampler(proc=self.proc, sysfs=self.sysfs).sample()["cpu_percent"])


    def test_processes_sort_by_memory_without_arguments(self):
        (self.proc / "123").mkdir()
        (self.proc / "123/status").write_text("Name:\tqs\nVmRSS:\t4096 kB\n")
        (self.proc / "456").mkdir()
        (self.proc / "456/status").write_text("Name:\tfoot\nVmRSS:\t8192 kB\n")
        (self.proc / "789").mkdir()
        (self.proc / "789/status").write_text("Name:\tno-rss\n")
        rows = performance.processes(self.proc, limit=2)
        self.assertEqual([row["pid"] for row in rows], [456, 123])
        self.assertEqual(rows[1]["rss_bytes"], 4096 * 1024)
        self.assertNotIn("cmdline", rows[0])


if __name__ == "__main__":
    unittest.main()
