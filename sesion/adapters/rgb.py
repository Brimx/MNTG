"""Adaptador RGB opcional y portable.

No asume la instalación de `vrgb`: detecta el proveedor disponible y degrada a
no disponible cuando falta. Otros proveedores (OpenRGB/sysfs) quedan como
adaptadores futuros; la UI no debe depender de la ruta personal del usuario.
"""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess

HEX_RE = re.compile(r"^[0-9a-fA-F]{6}$")


def provider(env=None):
    env = os.environ if env is None else env
    override = env.get("MNTG_RGB")
    if override:
        path = Path(override)
        return str(path) if path.is_file() and os.access(path, os.X_OK) else None
    if env.get("MNTG_TEST"):
        return None
    found = shutil.which("vrgb", path=env.get("PATH"))
    if found:
        return found
    default = Path("/usr/local/bin/vrgb")
    return str(default) if default.is_file() and os.access(default, os.X_OK) else None


def _run(argv, env, runner=None):
    if runner is not None:
        return runner(argv, env)
    return subprocess.run(argv, env=env, capture_output=True, text=True, timeout=6, check=True)


def _parse_status(text):
    result = {"model": None, "color": None, "brightness": None, "mode": None, "rainbow": None}
    for line in (text or "").splitlines():
        line = line.strip()
        if line.startswith("Model:"):
            result["model"] = line.split(":", 1)[1].strip() or None
        elif line.startswith("Saved color:"):
            value = line.split(":", 1)[1].strip().lstrip("#").lower()
            result["color"] = value if HEX_RE.fullmatch(value) else None
        elif line.startswith("Saved brightness:"):
            match = re.search(r"(\d+)", line.split(":", 1)[1])
            if match and 0 <= int(match.group(1)) <= 100:
                result["brightness"] = int(match.group(1))
        elif line.startswith("Saved mode:"):
            value = line.split(":", 1)[1].strip()
            result["mode"] = value or None
        elif line.startswith("OEM rainbow:"):
            value = line.split(":", 1)[1].strip().lower()
            if value.startswith("supported"):
                result["rainbow"] = True
            elif value.startswith("not supported"):
                result["rainbow"] = False
    return result


def _rainbow_access():
    base = Path("/sys/kernel/debug/asus-nb-wmi")
    return (all(os.access(base / name, os.W_OK) for name in ("method_id", "dev_id", "ctrl_param"))
            and os.access(base / "devs", os.R_OK))


def _config_error(env):
    # vrgb puede renombrar JSON corrupto incluso al consultar el estado.
    directory = Path(env["HOME"]) / ".config" / "vrgb"
    path = directory / "config.json"
    if directory.is_symlink() or path.is_symlink():
        return "La configuración RGB contiene un enlace simbólico."
    if path.exists():
        try:
            if not isinstance(json.loads(path.read_text()), dict):
                raise ValueError()
        except (OSError, ValueError):
            return "Revisa la configuración de vrgb antes de usar la iluminación."
    for entry in (directory, path):
        if entry.exists() and (entry.stat().st_uid != os.getuid() or not os.access(entry, os.W_OK)):
            return "La configuración de vrgb no permite guardar cambios."
    return None


def available(env=None):
    return provider(env) is not None


def status(env=None, runner=None):
    env = os.environ if env is None else env
    tool = provider(env)
    if not tool:
        return {"available": False, "provider": None, "error": "Sin proveedor RGB compatible",
                "model": None, "color": None, "brightness": None, "mode": None, "rainbow": None}
    if runner is None and env.get("HOME"):
        error = _config_error(env)
        if error:
            return {"available": False, "provider": "vrgb", "error": error}
    try:
        result = _run([tool, "status"], env, runner)
    except (OSError, subprocess.SubprocessError):
        return {"available": False, "provider": "vrgb", "error": "No se pudo consultar el proveedor RGB",
                "model": None, "color": None, "brightness": None, "mode": None, "rainbow": None}
    code = getattr(result, "returncode", 0)
    if isinstance(code, int) and code != 0:
        return {"available": False, "provider": "vrgb", "error": "El proveedor RGB no respondió",
                "model": None, "color": None, "brightness": None, "mode": None, "rainbow": None}
    parsed = _parse_status(getattr(result, "stdout", ""))
    if runner is None and parsed["rainbow"] and not _rainbow_access():
        parsed["rainbow"] = False
    return {"available": True, "provider": "vrgb", "error": None, **parsed}


def handle(request, env=None, runner=None):
    env = os.environ if env is None else env
    action = request.get("action")
    if action == "status":
        return status(env, runner)
    tool = provider(env)
    if not tool:
        raise ValueError("Sin proveedor RGB compatible")
    if runner is None:
        if env.get("MNTG_TEST") or not env.get("HOME") or _config_error(env):
            raise ValueError("No se puede escribir la iluminación en esta sesión")
        if action == "rainbow" and not _rainbow_access():
            raise ValueError("Control de arcoíris no disponible")
    if action == "color":
        color = request.get("color")
        if not isinstance(color, str) or not HEX_RE.fullmatch(color):
            raise ValueError("Color RGB inválido")
        argv = [tool, "set", color.lower()]
    elif action == "brightness":
        value = request.get("percent")
        if type(value) is not int or not 0 <= value <= 100:
            raise ValueError("Brillo RGB inválido")
        argv = [tool, "brightness", str(value)]
    elif action == "rainbow":
        state = request.get("enabled")
        if type(state) is not bool:
            raise ValueError("Estado rainbow inválido")
        argv = [tool, "rainbow", "on" if state else "off"]
    elif action == "restore":
        argv = [tool, "restore"]
    else:
        raise ValueError("Operación RGB inválida")
    try:
        result = _run(argv, env, runner)
    except (OSError, subprocess.SubprocessError) as error:
        raise ValueError("No se pudo aplicar el cambio RGB") from error
    code = getattr(result, "returncode", 0)
    if isinstance(code, int) and code != 0:
        raise ValueError("No se pudo aplicar el cambio RGB")
    return {"ok": True, "action": action}
