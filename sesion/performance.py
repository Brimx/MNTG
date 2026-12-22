"""Muestreador de rendimiento para MNTG, sin daemon ni privilegios."""
import argparse
from collections import deque
import json
import os
from pathlib import Path
import time

MAX_HISTORY = 60


def _read(path, default=None):
    try:
        return path.read_text().strip()
    except OSError:
        return default


def _int(path, default=None):
    value = _read(path)
    if value is None:
        return default
    try:
        return int(value.split()[0])
    except (ValueError, IndexError):
        return default


def _number(path, default=None):
    value = _read(path)
    if value is None:
        return default
    try:
        return float(value.split()[0])
    except (ValueError, IndexError):
        return default


def cpu_times(text):
    for line in text.splitlines():
        if line.startswith("cpu "):
            try:
                parts = [int(value) for value in line.split()[1:]]
            except ValueError:
                return None
            if len(parts) < 4:
                return None
            user, nice, system, idle = parts[:4]
            iowait = parts[4] if len(parts) > 4 else 0
            irq = parts[5] if len(parts) > 5 else 0
            softirq = parts[6] if len(parts) > 6 else 0
            steal = parts[7] if len(parts) > 7 else 0
            total = user + nice + system + idle + iowait + irq + softirq + steal
            return total, idle + iowait
    return None


def memory_info(proc):
    values = {}
    for line in (_read(proc / "meminfo", "") or "").splitlines():
        if ":" not in line:
            continue
        key, raw = line.split(":", 1)
        parts = raw.split()
        if parts and parts[0].isdigit():
            values[key] = int(parts[0]) * 1024
    total = values.get("MemTotal")
    available = values.get("MemAvailable")
    if available is None and None not in (values.get("MemFree"), values.get("Buffers"), values.get("Cached")):
        available = values["MemFree"] + values["Buffers"] + values["Cached"]
    if total is None or available is None:
        return None
    used = max(0, total - available)
    return {
        "total_bytes": total,
        "available_bytes": available,
        "used_bytes": used,
        "percent": round(used * 100 / total, 1) if total else None,
    }


def network_counters(proc):
    result = {}
    for line in (_read(proc / "net/dev", "") or "").splitlines()[2:]:
        if ":" not in line:
            continue
        name, raw = line.split(":", 1)
        parts = raw.split()
        if len(parts) < 9 or not parts[0].isdigit():
            continue
        result[name.strip()] = (int(parts[0]), int(parts[8]))
    return result


def temperatures(sysfs):
    hwmon = sysfs / "class/hwmon"
    if not hwmon.is_dir():
        return []
    readings = []
    for sensor in sorted(hwmon.glob("hwmon*")):
        chip = _read(sensor / "name", "desconocido") or "desconocido"
        for path in sorted(sensor.glob("temp*_input")):
            raw = _number(path)
            if raw is None:
                continue
            celsius = raw / 1000.0
            if not -50 <= celsius <= 200:
                continue
            label = _read(sensor / (path.name.replace("_input", "_label"))) or path.name.replace("_input", "")
            readings.append({"name": chip, "label": label, "celsius": round(celsius, 2)})
    return readings


def gpu_busy(sysfs):
    values = []
    for path in (sysfs / "class/drm").glob("card*/device/gpu_busy_percent"):
        value = _number(path)
        if value is not None and 0 <= value <= 100:
            values.append(value)
    return max(values) if values else None


def battery_info(sysfs):
    supply = sysfs / "class/power_supply"
    if not supply.is_dir():
        return None
    candidates = sorted(path for path in supply.glob("*") if _read(path / "type") == "Battery")
    if not candidates:
        return None
    bat = next((path for path in candidates if path.name == "BAT0"), candidates[0])
    capacity = _number(bat / "capacity")
    power = _number(bat / "power_now")
    if power is not None:
        power_w = power / 1_000_000
    else:
        voltage = _number(bat / "voltage_now")
        current = _number(bat / "current_now")
        power_w = ((voltage / 1_000_000) * abs(current / 1_000_000)
                   if voltage is not None and current is not None else None)
    return {
        "name": bat.name,
        "percent": capacity,
        "status": _read(bat / "status"),
        "power_w": round(power_w, 3) if power_w is not None else None,
    }


def root_storage(statvfs=os.statvfs, mount="/"):
    try:
        stats = statvfs(mount)
    except OSError:
        return None
    total = stats.f_blocks * stats.f_frsize
    free = stats.f_bfree * stats.f_frsize
    available = stats.f_bavail * stats.f_frsize
    used = max(0, total - free)
    return {
        "mount": mount,
        "total_bytes": total,
        "used_bytes": used,
        "available_bytes": available,
        "percent": round(used * 100 / total, 1) if total else None,
    }


class Sampler:
    def __init__(self, *, proc=Path("/proc"), sysfs=Path("/sys"), clock=time.monotonic,
                 wall=time.time, statvfs=os.statvfs, maxlen=MAX_HISTORY):
        self.proc = Path(proc)
        self.sysfs = Path(sysfs)
        self.clock = clock
        self.wall = wall
        self.statvfs = statvfs
        self.history = deque(maxlen=max(1, maxlen))
        self.paused = False
        self._discard_next = False
        self._cpu = None
        self._net = None
        self._net_name = None
        self._net_start = None
        self._net_interface = None
        self._last_clock = None

    def select_interface(self, interface=None):
        if interface:
            self._net_interface = interface
            return
        self._net_interface = None

    def pause(self):
        self.paused = True

    def resume(self):
        if not self.paused:
            return
        self.paused = False
        self._discard_next = True
        self._cpu = None
        self._net = None
        self._last_clock = None
        self.history.append({"gap": True, "at": self.wall()})

    def _cpu_percent(self):
        times = cpu_times(_read(self.proc / "stat", "") or "")
        if times is None:
            self._cpu = None
            return None
        if self._discard_next or self._cpu is None:
            self._cpu = times
            return None
        total, idle = times
        previous_total, previous_idle = self._cpu
        self._cpu = (total, idle)
        delta_total = total - previous_total
        delta_idle = idle - previous_idle
        if delta_total <= 0:
            return None
        return round(max(0.0, min(100.0, 100.0 * (delta_total - delta_idle) / delta_total)), 1)

    def _network_sample(self, now, counters):
        interface = self._net_interface
        if interface is None:
            interface = next((name for name in counters if name != "lo"), None)
        if interface is None or interface not in counters:
            if interface != self._net_name:
                self._net_name = interface
                self._net = None
                self._net_start = None
            return None
        rx, tx = counters[interface]
        if interface != self._net_name or self._net_start is None or self._net is None or self._discard_next:
            self._net_name = interface
            self._net_start = (rx, tx)
            self._net = (now, rx, tx)
            return {
                "interface": interface,
                "rx_rate": None,
                "tx_rate": None,
                "rx_total": 0,
                "tx_total": 0,
            }
        previous_time, previous_rx, previous_tx = self._net
        rx_total = max(0, rx - self._net_start[0])
        tx_total = max(0, tx - self._net_start[1])
        elapsed = now - previous_time if previous_time is not None else 0
        self._net = (now, rx, tx)
        if elapsed <= 0:
            rx_rate = tx_rate = None
        else:
            rx_rate = round(max(0, rx - previous_rx) / elapsed, 1)
            tx_rate = round(max(0, tx - previous_tx) / elapsed, 1)
        return {
            "interface": interface,
            "rx_rate": rx_rate,
            "tx_rate": tx_rate,
            "rx_total": rx_total,
            "tx_total": tx_total,
        }

    def sample(self):
        if self.paused:
            return None
        now = self.clock()
        discard = self._discard_next
        self._discard_next = False
        cpu = self._cpu_percent()
        counters = network_counters(self.proc)
        network = self._network_sample(now, counters)
        if discard and network is not None:
            network = dict(network, rx_rate=None, tx_rate=None)
        result = {
            "at": self.wall(),
            "cpu_percent": cpu,
            "ram": memory_info(self.proc),
            "network": network,
            "interfaces": list(counters),
            "temperatures": temperatures(self.sysfs),
            "gpu_busy_percent": gpu_busy(self.sysfs),
            "battery": battery_info(self.sysfs),
            "storage_root": root_storage(self.statvfs),
            "uptime_seconds": _number(self.proc / "uptime"),
        }
        self._last_clock = now
        self.history.append(result)
        return result


def processes(proc=Path("/proc"), limit=8):
    """Procesos con más memoria residente, sin comandos ni argumentos privados."""
    entries = []
    try:
        candidates = list(Path(proc).iterdir())
    except OSError:
        return []
    for entry in candidates:
        if not entry.name.isdigit():
            continue
        status = _read(entry / "status")
        if not status:
            continue
        name = None
        rss = None
        for line in status.splitlines():
            if line.startswith("Name:"):
                name = line.split(":", 1)[1].strip()
            elif line.startswith("VmRSS:"):
                parts = line.split(":", 1)[1].split()
                if parts and parts[0].isdigit():
                    rss = int(parts[0]) * 1024
        if not name:
            continue
        entries.append({"pid": int(entry.name), "name": name[:64], "rss_bytes": rss})
    entries.sort(key=lambda item: (item["rss_bytes"] is None, -(item["rss_bytes"] or 0), item["pid"]))
    return entries[:max(1, int(limit))]


def snapshot(proc=Path("/proc"), sysfs=Path("/sys")):
    return Sampler(proc=proc, sysfs=sysfs).sample()


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="action", required=True)
    sub.add_parser("snapshot")
    watch = sub.add_parser("watch")
    watch.add_argument("--interval", type=float, default=1.0)
    watch.add_argument("--count", type=int, default=1)
    args = parser.parse_args(argv)
    if args.action == "snapshot":
        print(json.dumps(snapshot(), ensure_ascii=False))
        return 0
    sampler = Sampler()
    for index in range(max(1, args.count)):
        if index:
            time.sleep(max(0.05, args.interval))
        print(json.dumps(sampler.sample(), ensure_ascii=False), flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
