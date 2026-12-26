"""Ajustes de capturas y grabaciones, compartidos por actions, recording y Ajustes."""
import json
import os
from pathlib import Path

DEFAULTS = {"screenshotDir": "", "recordDir": "", "save": True, "notify": True, "edit": False}


def path(env):
    """Ruta del archivo de ajustes, o None si el entorno no define dónde vive."""
    base = env.get("XDG_CONFIG_HOME")
    if not base:
        home = env.get("HOME")
        if not home:
            return None
        base = str(Path(home) / ".config")
    return Path(base) / "mntg" / "capture.json" if os.path.isabs(base) else None


def load(env):
    values = dict(DEFAULTS)
    target = path(env)
    if target is None:
        return values
    try:
        data = json.loads(target.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return values
    if isinstance(data, dict):
        values.update({key: data[key] for key, default in DEFAULTS.items()
                       if type(data.get(key)) is type(default)})
    return values


def folder(env, value):
    """Carpeta elegida en Ajustes, absoluta; None si está vacía o no es válida."""
    value = value.strip()
    if value == "~" or value.startswith("~/"):
        value = (env.get("HOME") or str(Path.home())) + value[1:]
    return Path(value) if os.path.isabs(value) else None
