"""Servicios de la sesión MNTG. Nunca se importa el entorno en systemd --user."""
from functools import lru_cache
import os
from pathlib import Path
import subprocess
import time

POLKIT = "/usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1"
MPRIS = "/usr/bin/mpris-proxy"
GESTOS = Path(__file__).resolve().with_name("adapters") / "gestures.py"
DAEMON = Path(__file__).resolve().parent.parent / "bin" / "mntg-daemon"
MONITOR_WATCH = Path(__file__).resolve().with_name("monitor_watch.py")
AUDIO_INHIBIT = Path(__file__).resolve().with_name("audio_inhibit.py")
MONITOR_WATCH_UNITS = ("hypr-monitor-watch.service", "monitor-watch.service")
AUDIO_INHIBIT_UNITS = ("hypr-audio-inhibit.service", "audio-inhibit.service")


def native():
    """El binario sustituye a los módulos Python; si falta o no arranca, estos son el respaldo."""
    return DAEMON.is_file() and os.access(DAEMON, os.X_OK) and _starts(str(DAEMON))


@lru_cache
def _starts(path):
    # Uno de otra arquitectura es ejecutable y aun así dejaría sin efecto las teclas de bloqueo.
    try:
        return subprocess.run([path, "--version"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                              stderr=subprocess.DEVNULL, timeout=2).returncode == 0
    except (OSError, subprocess.SubprocessError):
        return False


def _disabled(env):
    raw = env.get("MNTG_DISABLE_ADAPTERS", "")
    return {item.strip().lower() for item in raw.split(",") if item.strip()}


def bus(watch, env):
    root = Path(env["XDG_RUNTIME_DIR"])
    path = root / "bus"
    if env.get("MNTG_LAB") != "1":
        if not path.is_socket():
            raise RuntimeError("No hay un bus de sesión activo")
        return None, dict(env, DBUS_SESSION_BUS_ADDRESS=f"unix:path={path}")
    if os.path.lexists(path):
        raise RuntimeError("El bus privado ya está ocupado")
    address = f"unix:path={path}"
    private = dict(env, DBUS_SESSION_BUS_ADDRESS=address)
    proc = watch(["/usr/bin/dbus-daemon", "--session", "--nofork", "--nopidfile",
                  "--address=" + address], private)
    deadline = time.monotonic() + 4
    while not path.is_socket():
        if proc.poll() is not None or time.monotonic() >= deadline:
            raise RuntimeError("No se pudo crear el bus privado")
        time.sleep(.02)
    return proc, private


def configure(env):
    root = Path(env["XDG_RUNTIME_DIR"])
    if env.get("DBUS_SESSION_BUS_ADDRESS") != f"unix:path={root / 'bus'}":
        raise RuntimeError("Se esperaba el bus de sesión")
    if env.get("MNTG_LAB") != "1":
        try:
            subprocess.run(["/usr/bin/dbus-update-activation-environment", "WAYLAND_DISPLAY",
                            "HYPRLAND_INSTANCE_SIGNATURE", "XDG_CURRENT_DESKTOP", "XDG_SESSION_TYPE"],
                           env=env, check=False, timeout=4, stdout=subprocess.DEVNULL,
                           stderr=subprocess.DEVNULL)
        except (OSError, subprocess.SubprocessError):
            pass
        return
    # D-Bus activa Secret Service y los portales cuando un cliente los pide.
    folder = Path(env["XDG_CONFIG_HOME"]) / "xdg-desktop-portal"
    folder.mkdir(exist_ok=True)
    (folder / "hyprland-portals.conf").write_text(
        "[preferred]\ndefault=hyprland;gtk\norg.freedesktop.impl.portal.FileChooser=gtk\n"
        "org.freedesktop.impl.portal.ScreenCast=hyprland\n")
    subprocess.run(["/usr/bin/dbus-update-activation-environment", "WAYLAND_DISPLAY",
                    "HYPRLAND_INSTANCE_SIGNATURE", "XDG_CURRENT_DESKTOP", "XDG_SESSION_TYPE"],
                   env=env, check=True, timeout=4)


def running():
    """Solo nombres de ejecutables de este UID. No leer argumentos ni credenciales."""
    names = set()
    for path in Path("/proc").glob("[0-9]*/exe"):
        try:
            if path.lstat().st_uid == os.getuid():
                names.add(path.readlink().name)
        except OSError:
            continue
    return names


def active_user_units(units, runner=None):
    """Consulta de solo lectura para no duplicar unidades systemd --user ya activas."""
    run = subprocess.run if runner is None else runner
    active = set()
    for unit in units:
        try:
            result = run(["/usr/bin/systemctl", "--user", "is-active", "--quiet", unit],
                         check=False, timeout=2)
            if getattr(result, "returncode", 1) == 0:
                active.add(unit)
        except (OSError, subprocess.SubprocessError):
            continue
    return active


def optional(env):
    # El laboratorio usa un bus privado: un agente del bus compartido no sirve
    # aunque su ejecutable siga vivo. En la sesión diaria se reutiliza el agente
    # ya presente para conservar un único propietario.
    lab = env.get("MNTG_LAB") == "1"
    live = set() if lab else running()
    for executable in (POLKIT, MPRIS):
        if Path(executable).name not in live and os.access(executable, os.X_OK):
            yield [executable]
    has_daemon = native()
    if env.get("MNTG_TTY") and "gestures" not in _disabled(env):
        if has_daemon:
            yield [str(DAEMON), "gestures"]
        elif GESTOS.is_file():
            yield ["/usr/bin/python3", "-B", "-E", "-s", str(GESTOS)]
    if (has_daemon or MONITOR_WATCH.is_file()) and (lab or not active_user_units(MONITOR_WATCH_UNITS)):
        yield [str(DAEMON), "monitor-watch"] if has_daemon else ["/usr/bin/python3", "-B", "-E", "-s", str(MONITOR_WATCH)]
    if (has_daemon or AUDIO_INHIBIT.is_file()) and (lab or not active_user_units(AUDIO_INHIBIT_UNITS)):
        yield [str(DAEMON), "audio-inhibit"] if has_daemon else ["/usr/bin/python3", "-B", "-E", "-s", str(AUDIO_INHIBIT)]
