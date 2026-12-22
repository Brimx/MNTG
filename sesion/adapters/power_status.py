"""Comprobación sin escrituras de la política PPD del Vivobook S5406SA."""
from pathlib import Path
import re

from energy import ERRORS, query, read

# EPP y turbo siguen asus-turbo-guard. CachyOS enlaza PPD con scx_loader.
PROFILES = {
    "power-saver": ("power", "quiet", "PowerSave"),
    "balanced": ("balance_power", "balanced", "Auto"),
    "performance": ("performance", "performance", "Gaming"),
}


def observe(target, sysfs=Path("/sys"), run=query):
    epp, firmware, scheduler = PROFILES[target]
    cpu = sysfs / "devices/system/cpu"
    policies = list((cpu / "cpufreq").glob("policy*"))
    levels = {read(p / "energy_performance_preference") for p in policies}
    supplies = [p for p in (sysfs / "class/power_supply").glob("*") if read(p / "type") == "Mains"]
    online = {read(p / "online") for p in supplies}
    ac = True if "1" in online else False if online == {"0"} else None
    no_turbo = read(cpu / "intel_pstate/no_turbo")
    platform = read(sysfs / "firmware/acpi/platform_profile")
    ops = read(sysfs / "kernel/sched_ext/root/ops") or ""
    vivobook = read(sysfs / "class/dmi/id/board_name") == "S5406SA"

    def get(*args):
        try:
            return run(list(args))
        except ERRORS:
            return ""

    profile = get("/usr/bin/powerprofilesctl", "get")
    asus = re.search(r"Active profile:\s*(\w+)", get("/usr/bin/asusctl", "profile", "get"), re.I) if vivobook else None
    mode = re.search(r"running Lavd in (\w+) mode", get("/usr/bin/scxctl", "get"), re.I) if ops.startswith("lavd") else None
    problems = []
    if profile != target:
        problems.append("PPD")
    if (vivobook or platform) and platform not in ({"low-power", "quiet"} if target == "power-saver" else {firmware}):
        problems.append("Firmware")
    if vivobook:
        if not asus or asus[1].lower() != firmware:
            problems.append("ASUS")
        if levels != {epp}:
            problems.append("EPP")
        if (ac is None and target == "power-saver") or no_turbo != ("1" if ac is False and target == "power-saver" else "0"):
            problems.append("Turbo")
    if (vivobook or mode or ops.startswith("lavd")) and (not mode or mode[1].lower() != scheduler.lower()):
        problems.append("LAVD")
    return dict(profile=profile, platform=platform, asus=asus[1] if asus else "",
                epp=sorted(level for level in levels if level), no_turbo=no_turbo,
                lavd=mode[1] if mode else "", issues=problems, ac=ac)


def handle(request, env=None):
    if request.get("action") != "status" or request.get("target") not in PROFILES:
        raise ValueError("Perfil inválido")
    return observe(request["target"])
