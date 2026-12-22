"""Adaptadores opcionales de hardware y escritorio.

MNTG general funciona con APIs estándar (UPower/sysfs, PipeWire, NetworkManager,
BlueZ y Power Profiles). Los adaptadores específicos de un equipo viven aquí y
se activan solo cuando detectan su capacidad; `MNTG_DISABLE_ADAPTERS` permite
desactivarlos por nombre (charge, rgb, gestures, power).
"""
import importlib

ADAPTERS = ("charge", "rgb", "gestures", "power")


def disabled(env, name):
    raw = (env or {}).get("MNTG_DISABLE_ADAPTERS", "")
    return name.lower() in {item.strip().lower() for item in raw.split(",") if item.strip()}


def load(name):
    if name not in ADAPTERS:
        raise ValueError(f"Adaptador desconocido: {name}")
    return importlib.import_module(f"adapters.{name}")
