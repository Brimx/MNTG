"""Consulta y ajusta el límite de carga del Vivobook S5406SA."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import time

SYSFS = Path("/sys")
ASUSCTL = Path("/usr/bin/asusctl")
MIN_LIMIT = 20
MAX_LIMIT = 100


def valid(value):
    return type(value) is int and MIN_LIMIT <= value <= MAX_LIMIT


def observed(sysfs):
    dmi = sysfs / "class/dmi/id"
    battery = sysfs / "class/power_supply/BAT0"
    try:
        if (dmi / "board_vendor").read_text().strip().casefold() != "asustek computer inc.":
            return -1
        if (dmi / "board_name").read_text().strip() != "S5406SA":
            return -1
        if (battery / "type").read_text().strip() != "Battery":
            return -1
        value = int((battery / "charge_control_end_threshold").read_text().strip())
    except (OSError, ValueError):
        return -1
    return value if valid(value) else -1


def status(sysfs, asusctl):
    limit = observed(sysfs)
    if limit < 0:
        return {"limit": limit, "available": False, "message": "Límite de carga no disponible."}
    if not asusctl.is_file() or not os.access(asusctl, os.X_OK):
        return {"limit": limit, "available": False, "message": "asusctl no está disponible."}
    return {"limit": limit, "available": True, "message": ""}


def available(sysfs=SYSFS, asusctl=ASUSCTL):
    return status(sysfs, asusctl)["available"]


def apply_limit(value, *, sysfs=SYSFS, asusctl=ASUSCTL, run=subprocess.run, pause=time.sleep):
    state = status(sysfs, asusctl)
    if not state["available"]:
        return state, False
    if not valid(value):
        return dict(state, message="El límite debe ser un entero entre 20 y 100 %."), False
    if state["limit"] == value:
        return dict(state, message=f"Límite de carga confirmado en {value} %."), True
    try:
        run([str(asusctl), "battery", "limit", str(value)], check=True, timeout=5,
            capture_output=True)
    except subprocess.TimeoutExpired:
        return dict(status(sysfs, asusctl), message="asusctl no respondió a tiempo."), False
    except (OSError, subprocess.CalledProcessError):
        return dict(status(sysfs, asusctl), message="asusctl rechazó el cambio de límite."), False
    for attempt in range(11):
        if attempt:
            pause(.1)
        state = status(sysfs, asusctl)
        if state["limit"] == value:
            return dict(state, message=f"Límite de carga confirmado en {value} %."), True
        if not state["available"]:
            break
    return dict(state, message="El equipo no confirmó el límite solicitado."), False


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    commands.add_parser("status")
    change = commands.add_parser("set")
    change.add_argument("limit", type=int)
    args = parser.parse_args()
    if args.action == "status":
        print(json.dumps(status(SYSFS, ASUSCTL)))
        return 0
    result, success = apply_limit(args.limit)
    print(json.dumps(result))
    return 0 if success else 1


if __name__ == "__main__":
    raise SystemExit(main())
