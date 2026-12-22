"""Acciones del fondo y preferencias privadas de ventanas del laboratorio."""
import os
from pathlib import Path
import subprocess
import tempfile

import app_theme

# El lector Lua acepta exclusivamente estas claves y rangos numéricos.
OPTIONS = {
    "rounding": (0, 30), "border": (1, 6), "shadow": (1, 1), "blur": (1, 1),
    "music": (1, 1), "communication": (1, 1), "todo": (1, 1), "sysmon": (1, 1),
}
DEFAULTS = {key: value for key, (value, _) in OPTIONS.items()}


def _read(path):
    values = DEFAULTS.copy()
    if path.exists():
        for line in path.read_text().splitlines():
            key, _, value = line.partition("=")
            if key in OPTIONS and value.isascii() and value.isdigit() and int(value) <= OPTIONS[key][1]:
                values[key] = int(value)
    return values


def _write(path, values):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd, name = tempfile.mkstemp(dir=path.parent)
    try:
        with os.fdopen(fd, "w") as output:
            output.writelines(f"{key}={values[key]}\n" for key in OPTIONS)
        os.replace(name, path)
    finally:
        Path(name).unlink(missing_ok=True)


def _directory(env):
    home = Path(env["HOME"])
    try:
        result = subprocess.run(["/usr/bin/xdg-user-dir", "DESKTOP"], env=env,
                                check=True, capture_output=True, text=True, timeout=2)
        folder = Path(result.stdout.rstrip("\n"))
        if folder.is_absolute() and folder.is_dir():
            return folder
    except (OSError, subprocess.SubprocessError):
        pass
    return home


def _reload(env):
    reply = subprocess.run(["/usr/bin/hyprctl", "reload"], env=env, check=True,
                           capture_output=True, text=True, timeout=6)
    if reply.stdout.strip() != "ok":
        raise OSError("Hyprland rechazó la recarga")


def handle(request, env=None):
    env = os.environ if env is None else env
    action = request["action"]
    path = Path(env.get("MNTG_WINDOW_PREFS") or Path(env["XDG_CONFIG_HOME"]) / "mntg" / "windows.conf")
    if action == "status":
        return {"values": _read(path), "defaults": DEFAULTS}
    if (env.get("MNTG_TEST") or not env.get("HYPRLAND_INSTANCE_SIGNATURE")
            or not path.is_absolute()):
        raise ValueError("Fuera del laboratorio")
    if action == "apply":
        values = request["values"]
        if not isinstance(values, dict) or values.keys() != OPTIONS.keys() or any(
                type(values[k]) is not int or not 0 <= values[k] <= limit
                for k, (_, limit) in OPTIONS.items()):
            raise ValueError("Preferencias inválidas")
        previous = _read(path)
        if request.get("original") != previous:
            raise ValueError("Preferencias modificadas")
        existed = path.exists()
        _write(path, values)
        try:
            _reload(env)
        except (OSError, subprocess.SubprocessError):
            if existed:
                _write(path, previous)
            else:
                path.unlink(missing_ok=True)
            _reload(env)
            raise
        return {"values": values, "defaults": DEFAULTS}
    if action not in ("terminal", "folder"):
        raise ValueError("Acción desconocida")
    directory = _directory(env)
    child_env = dict(env)
    if action == "terminal":
        profile = env.get("MNTG_TERMINAL")
        argv = [profile] if profile else ["/usr/bin/foot", "/bin/bash", "--noprofile", "--norc"]
    else:
        argv = ["/usr/bin/thunar", str(directory)]
        override = app_theme.launch_override({"exec_argv": argv}, env)
        if override:
            child_env.update(override["env"])
            argv = override["argv"]
    subprocess.Popen(argv, env=child_env, cwd=directory, start_new_session=True,
                     stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return {"launched": True}
