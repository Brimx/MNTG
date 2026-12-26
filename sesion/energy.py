"""Energía de la sesión MNTG. Los servicios son de activación explícita."""
import argparse
import importlib.util
import json
import os
from pathlib import Path
import select
import shlex
import shutil
import signal
import socket
import subprocess
import sys
import time

import services

SCRIPT = Path(__file__).resolve()
PYTHON = ["/usr/bin/python3", "-B", "-E", "-s"]
HYPRIDLE = "/usr/bin/hypridle"
HYPRLOCK = "/usr/bin/hyprlock"
DURATIONS = {"30m": 1800, "1h": 3600, "until": None}
# Política de inactividad: 180 s bloqueo, 210 s apagado de salidas y
# 300 s suspensión. MNTG usa suspensión estándar de logind.
IDLE_POLICY = {"lock": 180, "display_off": 210, "suspend": 300, "inhibit_sleep": 3}
LOGIN = ["org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager"]
SCREENSAVER = "org.freedesktop.ScreenSaver"
IDLE_ACTIONS = ("idle-lock", "idle-off", "idle-suspend")
CALLBACKS = (*IDLE_ACTIONS, "external-lock", "lock-changed", "resume")
LOCK_ACTIONS = ("lock", "lock-suspend", "external-lock", "idle-lock", "idle-suspend")
LOCK_SETTLE = 0.5
LOCK_RESTARTS, LOCK_WINDOW = 3, 60
ERRORS = (OSError, RuntimeError, subprocess.SubprocessError, ValueError)


LOCK_DAYS = ("lunes", "martes", "miércoles", "jueves", "viernes", "sábado", "domingo")
LOCK_MONTHS = ("enero", "febrero", "marzo", "abril", "mayo", "junio", "julio", "agosto",
               "septiembre", "octubre", "noviembre", "diciembre")


def lock_date(now=None):
    now = now or time.localtime()
    return f"{LOCK_DAYS[now.tm_wday]}, {now.tm_mday} de {LOCK_MONTHS[now.tm_mon - 1]}"


def lock_appearance(env):
    """Fondo y colores actuales. Ningún fallo aquí puede impedir el bloqueo."""
    colors = {"primary": "77a5ff", "surfaceContainer": "121316", "onSurfaceVariant": "aab1c0"}
    wallpaper = None
    try:
        import appearance
        try:
            document = appearance.load_manifest(env)
            if document:
                colors = appearance.validate_theme(document["theme"])
                wallpaper = (document.get("metadata") or {}).get("path")
        except Exception as error:
            print(f"Bloqueo sin paleta: {error}", file=sys.stderr, flush=True)
        if not wallpaper or not Path(wallpaper).is_file():
            import wallpapers
            wallpaper = (wallpapers.default_entry(env) or {}).get("path")
        if wallpaper and (not Path(wallpaper).is_file() or "\n" in wallpaper or "{{" in wallpaper):
            wallpaper = None
    except Exception as error:
        print(f"Bloqueo sin fondo: {error}", file=sys.stderr, flush=True)
        wallpaper = None
    return wallpaper, colors


def lock_config(env):
    """hyprlock.conf: fondo desenfocado y una hoja marfil como la del calendario."""
    wallpaper, colors = lock_appearance(env)
    accent, surface = colors["primary"], colors["surfaceContainer"]
    muted = colors["onSurfaceVariant"]
    # En hyprlang "#" abre un comentario y "##" es el carácter literal.
    image = f"    path = {wallpaper.replace('#', '##')}\n" if wallpaper else ""
    date = shlex.join([*PYTHON, str(SCRIPT), "lock-date"]).replace("#", "##")

    def shape(width, height, color, y, zindex):
        return f"""shape {{
    monitor =
    size = {width}, {height}
    color = rgb({color})
    rounding = {3 if height > 8 else 0}
    position = 0, {y}
    halign = center
    valign = center
    zindex = {zindex}
}}
"""

    def label(text, family, size, color, y):
        return f"""label {{
    monitor =
    text = {text}
    font_family = {family}
    font_size = {size}
    color = rgb({color})
    position = 0, {y}
    halign = center
    valign = center
    zindex = 3
}}
"""

    return f"""general {{
    hide_cursor = false
    fail_timeout = 5000
}}
auth {{
    pam {{
        enabled = true
        module = hyprlock
    }}
    fingerprint {{
        enabled = false
    }}
}}
background {{
    monitor =
{image}    color = rgb({surface})
    blur_passes = 3
    blur_size = 7
    brightness = 0.55
}}
""" + "".join((
        shape(340, 300, "e9e2d0", 90, 1),
        shape(340, 8, "b33625", 236, 2),
        shape(292, 1, "c9c0ad", 30, 2),
        label("MNTG", "IBM Plex Mono", 12, "0b0c0e", 204),
        label("$TIME", "Stack Sans Notch", 68, "0b0c0e", 115),
        label(f"cmd[update:60000] {date}", "Stack Sans Headline", 16, "b33625", -8),
        f"""input-field {{
    monitor =
    size = 340, 48
    position = 0, -100
    halign = center
    valign = center
    zindex = 3
    outline_thickness = 2
    inner_color = rgb(0b0c0e)
    outer_color = rgb({accent})
    check_color = rgb({accent})
    fail_color = rgb(ff766b)
    capslock_color = rgb(e5b567)
    font_color = rgb(f2ede4)
    font_family = Stack Sans Text
    placeholder_text = Contraseña
    fail_text = $FAIL · intentos: $ATTEMPTS
    fade_on_empty = false
    rounding = 3
}}
""",
        label("cmd[update:500] grep -qs 1 /sys/class/leds/*capslock/brightness "
              "&& echo 'Bloq Mayús activado' || true", "Stack Sans Text", 13, "e5b567", -144),
        label("Teclado: $LAYOUT", "IBM Plex Mono", 11, muted, -172),
    ))


def write_lock_config(folder, env):
    try:
        temporary = folder / f".hyprlock.conf.{os.getpid()}"
        temporary.write_text(lock_config(env))
        temporary.replace(folder / "hyprlock.conf")
    except (OSError, ValueError) as error:
        print(f"Bloqueo: se conserva la configuración anterior ({error})", file=sys.stderr, flush=True)


def stage(env):
    if env.get("MNTG_ENERGY") != "1":
        return
    root = Path(env["XDG_RUNTIME_DIR"]).resolve()
    folder = Path(env["XDG_CONFIG_HOME"]).resolve()
    if env.get("MNTG_LAB") == "1":
        if not folder.is_relative_to(root) or folder == root:
            raise RuntimeError("Se requiere configuración de energía privada")
        folder = folder / "mntg-energy"
    else:
        folder = folder / "mntg" / "energy"
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    env["MNTG_ENERGY_DIR"] = str(folder)
    client = [str(services.DAEMON), "energy-call"] if services.native() else [*PYTHON, str(SCRIPT)]
    cmd = shlex.join(client)
    (folder / "hypridle.conf").write_text(f"""
general {{
    lock_cmd = {cmd} external-lock
    before_sleep_cmd = {cmd} external-lock
    after_sleep_cmd = {cmd} resume
    on_lock_cmd = {cmd} lock-changed
    on_unlock_cmd = {cmd} lock-changed
    inhibit_sleep = {IDLE_POLICY["inhibit_sleep"]}
}}
listener {{
    timeout = {IDLE_POLICY["lock"]}
    on-timeout = {cmd} idle-lock
}}
listener {{
    timeout = {IDLE_POLICY["display_off"]}
    on-timeout = {cmd} idle-off
    on-resume = {cmd} resume
}}
listener {{
    timeout = {IDLE_POLICY["suspend"]}
    on-timeout = {cmd} idle-suspend
}}
""")
    write_lock_config(folder, env)


def optional(env):
    if env.get("MNTG_ENERGY") != "1" or "MNTG_ENERGY_DIR" not in env:
        return
    missing = [tool for tool in (HYPRIDLE, HYPRLOCK) if not os.access(tool, os.X_OK)]
    native = services.native()
    if missing or (not native and importlib.util.find_spec("gi") is None):
        print("Energía privada no disponible. Requiere hypridle, hyprlock y PyGObject.", flush=True)
        return
    if native:
        yield [str(services.DAEMON), "energy", "--script", str(SCRIPT)]
    else:
        yield [*PYTHON, str(SCRIPT), "daemon"]


def boottime():
    return time.clock_gettime(time.CLOCK_BOOTTIME)


def query(argv, *, env=None):
    return subprocess.check_output(argv, text=True, stderr=subprocess.PIPE, timeout=2, env=env).strip()


def login_call(method, *args, interactive=False):
    return query(["busctl", "--system", "--auto-start=no",
                  "--allow-interactive-authorization=" + ("yes" if interactive else "no"),
                  "call", *LOGIN, method, *args])


def active_audio(query_streams=query):
    """Detecta reproducción y captura, incluidas aplicaciones sin ventana."""
    for kind in ("sink-inputs", "source-outputs"):
        rows = json.loads(query_streams(["pactl", "-f", "json", "list", kind]))
        if any(not row.get("corked", True) and not row.get("mute", False) for row in rows):
            return True
    return False


def stop_recording(env):
    if recorder := env.get("MNTG_RECORDER"):
        try:
            query([*PYTHON, recorder, "stop"])
        except (OSError, subprocess.SubprocessError) as error:
            print(f"Grabación antes del bloqueo: {error}", file=sys.stderr, flush=True)


class Locker:
    """hyprlock en su propia sesión: la caída del daemon no lo arrastra."""
    def __init__(self, config, clock=time.monotonic, prepare=None):
        self.config, self.clock, self.prepare = config, clock, prepare
        self.process = None
        self.restarts = []

    def running(self):
        return self.process is not None and self.process.poll() is None

    def start(self):
        if self.prepare:
            self.prepare()
        process = subprocess.Popen([HYPRLOCK, "-c", str(self.config)], start_new_session=True)
        try:
            code = process.wait(timeout=LOCK_SETTLE)
        except subprocess.TimeoutExpired:
            self.process = process
        else:
            raise RuntimeError(f"hyprlock terminó al arrancar (código {code})")

    def check(self):
        """Código 0 es un desbloqueo; otro deja la sesión bloqueada sin cliente."""
        if self.process is None or (code := self.process.poll()) is None:
            return
        self.process = None
        if code == 0:
            return
        now = self.clock()
        self.restarts = [start for start in self.restarts if now - start < LOCK_WINDOW]
        while len(self.restarts) < LOCK_RESTARTS:
            self.restarts.append(now)
            try:
                return self.start()
            except (OSError, RuntimeError) as error:
                print(f"Relanzando hyprlock: {error}", file=sys.stderr, flush=True)
        raise RuntimeError("hyprlock falla repetidamente; no se relanza más")


class ScreenSaver:
    def __init__(self, address, pid):
        from gi.repository import Gio, GLib
        self.gio, self.glib = Gio, GLib
        try:
            self.bus = Gio.DBusConnection.new_for_address_sync(
                address, Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT |
                Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION, None, None)
        except GLib.Error as error:
            raise RuntimeError(str(error)) from error
        self.pid = pid
        self.owner = None
        self.cookie = None

    def call(self, name, path, interface, method, signature, values):
        try:
            reply = self.bus.call_sync(
                name, path, interface, method, self.glib.Variant(signature, values),
                None, self.gio.DBusCallFlags.NO_AUTO_START, 800, None)
        except self.glib.Error as error:
            raise RuntimeError(str(error)) from error
        return reply.unpack()

    def service(self, method, signature="()", values=()):
        if self.owner is None:
            dbus = ("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus")
            owner, = self.call(*dbus, "GetNameOwner", "(s)", (SCREENSAVER,))
            pid, = self.call(*dbus, "GetConnectionUnixProcessID", "(s)", (owner,))
            if pid != self.pid:
                raise RuntimeError("ScreenSaver pertenece a otro proceso")
            self.owner = owner
        return self.call(self.owner, "/org/freedesktop/ScreenSaver", SCREENSAVER,
                         method, signature, values)

    def inhibit(self, wanted):
        if wanted and self.cookie is None:
            self.cookie, = self.service("Inhibit", "(ss)", ("MNTG", "Vigilia o audio"))
        elif not wanted and self.cookie is not None:
            self.service("UnInhibit", "(u)", (self.cookie,))
            self.cookie = None

    def locked(self):
        return self.service("GetActive") == (True,)


class Policy:
    def __init__(self, saver, lock, dpms, login=login_call, clock=boottime, wall=time.time):
        self.saver, self.lock, self.dpms, self.login = saver, lock, dpms, login
        self.clock, self.wall = clock, wall
        self.awake = False
        self.deadline = self.expires = None
        self.audio = False
        self.locked = False
        self.pending = None
        self.error = None

    def apply(self):
        self.saver.inhibit(self.awake or self.audio)

    def set_awake(self, mode):
        if mode == "off":
            self.awake = False
            self.deadline = self.expires = None
        else:
            if mode not in DURATIONS:
                raise ValueError(f"Duración de vigilia desconocida: {mode}")
            duration = DURATIONS[mode]
            if not self.locked:
                self.awake = True
                self.deadline = self.clock() + duration if duration is not None else None
                self.expires = self.wall() + duration if duration is not None else None
        self.apply()

    def action(self, action, option=""):
        if action == "status":
            return
        if action == "awake":
            self.error = None
            self.refresh_lock()
            self.set_awake(option or ("off" if self.awake else "until"))
            return
        if action in IDLE_ACTIONS and (self.awake or self.audio):
            return
        if action in ("lock", "lock-suspend", "external-lock"):
            self.error = None
            # Un fallo al liberar vigilia nunca impide bloquear manualmente.
            try:
                self.set_awake("off")
            except RuntimeError as error:
                self.error = str(error)
        if action == "lock-changed":
            self.refresh_lock()
        elif action == "resume":
            self.pending = None
            self.dpms(True)
        elif action == "idle-off":
            self.dpms(False)
        elif action in ("lock", "lock-suspend", "external-lock", "idle-lock", "idle-suspend"):
            self.lock()
            if action in ("lock-suspend", "idle-suspend"):
                self.pending = self.clock() + 4, action == "lock-suspend"

    def refresh_lock(self):
        try:
            self.locked = self.saver.locked()
        except RuntimeError:
            self.locked = False
        if self.locked and self.awake:
            self.set_awake("off")

    def tick(self):
        if self.deadline is not None and self.clock() >= self.deadline:
            self.set_awake("off")
        if self.pending is None:
            return
        self.refresh_lock()
        deadline, interactive = self.pending
        if self.clock() >= deadline:
            self.pending = None
            raise RuntimeError("El compositor no confirmó el bloqueo a tiempo")
        if not self.locked:
            return
        self.pending = None
        if not interactive and (self.awake or self.audio):
            return
        support = self.login("CanSuspend")
        if support != 's "yes"' and not (interactive and support == 's "challenge"'):
            raise RuntimeError("Suspensión no disponible o sin autorización")
        if not self.saver.locked():
            raise RuntimeError("No hay bloqueo confirmado para suspender")
        self.login("SuspendWithFlags", "t", "1",
                   interactive=interactive and support == 's "challenge"')

    def status(self):
        applied = self.saver.cookie is not None
        return {"awake": self.awake and applied, "awake_until": self.expires if applied else None,
                "audio": self.audio and applied, "locked": self.locked, "error": self.error}


def save_status(path, status):
    tmp = path.with_suffix(".tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "w") as output:
        json.dump(status, output)
    tmp.replace(path)


def daemon(env):
    root = Path(env["XDG_RUNTIME_DIR"])
    address = f"unix:path={root / 'bus'}"
    if env.get("MNTG_ENERGY") != "1" or env.get("DBUS_SESSION_BUS_ADDRESS") != address:
        raise RuntimeError("Energía requiere habilitación y bus de sesión activos")
    folder = Path(env["MNTG_ENERGY_DIR"])
    endpoint = root / "mntg-energy.sock"
    status_path = root / "mntg-energy.json"
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as server:
        if os.path.lexists(endpoint):
            if not endpoint.is_socket() or endpoint.is_symlink():
                raise RuntimeError("El socket de energía está ocupado")
            endpoint.unlink()
        server.bind(str(endpoint))
        server.listen()
        locker = Locker(folder / "hyprlock.conf",
                        prepare=lambda: write_lock_config(folder, env))

        def lock():
            if locker.running():
                return
            stop_recording(env)
            locker.start()

        def dpms(on):
            value = "on" if on else "off"
            query(["hyprctl", "eval", f'hl.dispatch(hl.dsp.dpms({{ action = "{value}" }}))'])

        idle = None
        audio_sub = None
        try:
            idle = subprocess.Popen([HYPRIDLE, "-c", str(folder / "hypridle.conf")])
            saver = ScreenSaver(address, idle.pid)
            policy = Policy(saver, lock, dpms)
            previous = None
            audio_dirty = True
            fallback_probe = 0.0
            if env.get("PULSE_SERVER") and shutil.which("pactl"):
                try:
                    audio_sub = subprocess.Popen(
                        ["pactl", "subscribe"],
                        stdin=subprocess.DEVNULL,
                        stdout=subprocess.PIPE,
                        stderr=subprocess.DEVNULL,
                    )
                    os.set_blocking(audio_sub.stdout.fileno(), False)
                except OSError:
                    audio_sub = None
            while idle.poll() is None:
                try:
                    now = boottime()
                    if audio_dirty or (audio_sub is None and now >= fallback_probe):
                        audio_dirty = False
                        fallback_probe = now + 5.0
                        if env.get("PULSE_SERVER"):
                            try:
                                policy.audio = active_audio()
                            except ERRORS:
                                policy.audio = False
                        policy.apply()
                    locker.check()
                    policy.tick()
                except ERRORS as error:
                    policy.error = str(error)
                status = policy.status()
                if status != previous:
                    save_status(status_path, status)
                    previous = status
                watch_fds = [server]
                if audio_sub is not None and audio_sub.poll() is None and audio_sub.stdout is not None:
                    watch_fds.append(audio_sub.stdout)
                elif audio_sub is not None:
                    audio_sub = None
                ready, _, _ = select.select(watch_fds, [], [], 1.0)
                if not ready:
                    continue
                if audio_sub is not None and audio_sub.stdout in ready:
                    try:
                        chunk = audio_sub.stdout.read(4096) or b""
                    except OSError:
                        chunk = b""
                    if not chunk:
                        audio_sub = None
                    elif b"sink-input" in chunk or b"source-output" in chunk:
                        audio_dirty = True
                if server not in ready:
                    continue
                connection, _ = server.accept()
                with connection:
                    connection.settimeout(.4)
                    try:
                        action, _, option = connection.recv(128).decode().partition(" ")
                        if action not in ("status", "lock", "lock-suspend", "awake", *CALLBACKS):
                            raise ValueError("Acción de energía desconocida")
                        policy.action(action, option)
                        response = policy.status()
                        if action != "status":
                            response["error"] = None
                        status = policy.status()
                        if status != previous:
                            save_status(status_path, status)
                            previous = status
                    except ERRORS as error:
                        response = {"error": str(error)}
                    try:
                        connection.sendall(json.dumps(response).encode())
                    except OSError:
                        pass
            raise RuntimeError(f"hypridle terminó con código {idle.returncode}")
        finally:
            if audio_sub is not None and audio_sub.poll() is None:
                audio_sub.terminate()
                try:
                    audio_sub.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    audio_sub.kill()
            if idle is not None and idle.poll() is None:
                idle.terminate()
            # hyprlock no se detiene aquí: la pantalla debe permanecer bloqueada.
            # Termina solo si se cierra el compositor.
            endpoint.unlink(missing_ok=True)
            status_path.unlink(missing_ok=True)


def number(path, divisor=1):
    try:
        return int(path.read_text().strip()) / divisor
    except (OSError, ValueError):
        return None


def read(path):
    try:
        return path.read_text().strip() or None
    except OSError:
        return None


def hardware_capabilities(sysfs=Path("/sys"), which=shutil.which):
    """Capacidades reales del equipo; las funciones ASUS solo se activan en Vivobook S5406SA."""
    sysfs = Path(sysfs)
    dmi = sysfs / "class/dmi/id"
    vendor = read(dmi / "board_vendor") or ""
    board = read(dmi / "board_name") or ""
    supply = sysfs / "class/power_supply"
    batteries = sorted(path for path in supply.glob("*") if read(path / "type") == "Battery")
    portable = bool(batteries)
    asus_vivobook = (vendor.casefold() == "asustek computer inc." and board == "S5406SA")
    asusctl = bool(which("asusctl"))
    battery = next((path for path in batteries if path.name == "BAT0"), batteries[0] if batteries else None)
    charge_limit = bool(asus_vivobook and asusctl and battery is not None
                        and (battery / "charge_control_end_threshold").is_file())
    hwmon = sysfs / "class/hwmon"
    fans = bool(asus_vivobook and hwmon.is_dir() and any(
        read(sensor / "name") == "asus" and any(sensor.glob("fan*_input"))
        for sensor in hwmon.glob("hwmon*")))
    return {
        "portable": portable,
        "asus_vivobook": asus_vivobook,
        "charge_limit": charge_limit,
        "asus_fans": fans,
        "asus_rgb": bool(asus_vivobook and asusctl),
        "howdy_present": (sysfs.parent / "usr/lib/security/howdy").is_dir(),
        "power_profiles": bool(which("powerprofilesctl")),
        "scx": (sysfs / "kernel/sched_ext/root/ops").is_file(),
    }


def diagnose(sysfs=Path("/sys"), command=query):
    supply = sysfs / "class/power_supply"
    batteries = sorted(path for path in supply.glob("*") if read(path / "type") == "Battery")
    bat = next((path for path in batteries if path.name == "BAT0"), batteries[0] if batteries else None)
    battery = None
    if bat is not None:
        battery = {"name": bat.name, "status": read(bat / "status"),
                   "percent": number(bat / "capacity"),
                   "threshold_percent": number(bat / "charge_control_end_threshold"),
                   "cycles": number(bat / "cycle_count"),
                   "time_to_full_seconds": number(bat / "time_to_full_now"),
                   "time_to_empty_seconds": number(bat / "time_to_empty_now")}
        for name in ("power_now", "energy_now", "energy_full", "energy_full_design"):
            battery[name + ("_w" if name == "power_now" else "_wh")] = number(bat / name, 1_000_000)
        voltage = number(bat / "voltage_now", 1_000_000)
        if battery["power_now_w"] is None:
            current = number(bat / "current_now", 1_000_000)
            if voltage is not None and current is not None:
                battery["power_now_w"] = voltage * abs(current)
        if voltage is not None:
            for key, source in (("energy_now_wh", "charge_now"),
                                ("energy_full_wh", "charge_full"),
                                ("energy_full_design_wh", "charge_full_design")):
                if battery[key] is None:
                    charge = number(bat / source, 1_000_000)
                    if charge is not None:
                        battery[key] = charge * voltage
        full, design = battery["energy_full_wh"], battery["energy_full_design_wh"]
        battery["health_percent"] = full / design * 100 if full is not None and design else None
    sources = [{"name": path.name, "type": read(path / "type"), "online": number(path / "online")}
               for path in sorted(supply.glob("*")) if (path / "online").exists()]
    hwmon = sysfs / "class/hwmon"
    fans = [{"label": read(fan.with_name(fan.name.replace("_input", "_label"))),
             "rpm": number(fan)} for sensor in sorted(hwmon.glob("hwmon*"))
            if read(sensor / "name") == "asus" for fan in sorted(sensor.glob("fan*_input"))]
    profile = None
    for service in ("org.freedesktop.UPower.PowerProfiles", "net.hadess.PowerProfiles"):
        try:
            response = command(["busctl", "--system", "--auto-start=no", "call",
                                service, "/" + service.replace(".", "/"),
                                "org.freedesktop.DBus.Properties", "Get", "ss",
                                service, "ActiveProfile"])
            variant, value_type, value = shlex.split(response)
            if variant == "v" and value_type == "s":
                profile = value
                break
        except ERRORS:
            continue
    sleep = {}
    for method in ("CanSuspend", "CanHibernate", "CanSuspendThenHibernate"):
        try:
            value_type, value = shlex.split(command(["busctl", "--system", "--auto-start=no",
                                                   "call", *LOGIN, method]))
            sleep[method] = value if value_type == "s" else None
        except ERRORS:
            sleep[method] = None
    return {"battery": battery, "sources": sources, "fans": fans, "power_profile": profile,
            "sleep": sleep,
            "capabilities": hardware_capabilities(sysfs),
            "idle_policy": dict(IDLE_POLICY),
            "no_turbo": number(sysfs / "devices/system/cpu/intel_pstate/no_turbo"),
            "epp": sorted({value for path in (sysfs / "devices/system/cpu/cpufreq").glob(
                "policy*/energy_performance_preference") if (value := read(path))}),
            "scheduler": read(sysfs / "kernel/sched_ext/root/ops")}


def request(env, message):
    endpoint = Path(env["XDG_RUNTIME_DIR"]) / "mntg-energy.sock"
    with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
        client.settimeout(5)
        client.connect(str(endpoint))
        client.sendall(message.encode())
        return json.loads(client.recv(4096))


def lock_without_daemon(env):
    folder = env.get("MNTG_ENERGY_DIR")
    if not folder:
        raise RuntimeError("Sin configuración de bloqueo de MNTG")
    stop_recording(env)
    write_lock_config(Path(folder), env)
    Locker(Path(folder) / "hyprlock.conf").start()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["daemon", "diagnose", "status", "lock", "lock-suspend",
                                          "awake", "lock-date",
                                          "write-lock-config", *CALLBACKS])
    parser.add_argument("duration", nargs="?", choices=[*DURATIONS, "off"])
    args = parser.parse_args()
    if args.duration is not None and args.action != "awake":
        parser.error("La duración solo se acepta con awake")
    if args.action == "lock-date":
        print(lock_date())
        return 0
    try:
        if args.action == "write-lock-config":
            # El daemon nativo delega aquí la paleta y el fondo antes de bloquear.
            write_lock_config(Path(os.environ["MNTG_ENERGY_DIR"]), os.environ)
            return 0
        if args.action == "diagnose":
            print(json.dumps(diagnose()))
            return 0
        if args.action == "daemon":
            def stop(signum, frame):
                raise SystemExit(128 + signum)
            signal.signal(signal.SIGTERM, stop)
            return daemon(os.environ)
        try:
            status = request(os.environ, " ".join(filter(None, (args.action, args.duration))))
        except (OSError, ValueError) as error:
            # Bloquear nunca depende de que el daemon siga vivo.
            if args.action not in LOCK_ACTIONS:
                raise
            print(f"MNTG energía: daemon sin respuesta ({error}); bloqueo directo", file=sys.stderr)
            lock_without_daemon(os.environ)
            if args.action in ("lock-suspend", "idle-suspend"):
                raise RuntimeError("Bloqueado sin suspender: no hay daemon que confirme el bloqueo")
            return 0
        if args.action == "status":
            print(json.dumps(status))
        elif status["error"]:
            raise RuntimeError(status["error"])
        return 0
    except (*ERRORS, KeyError) as error:
        print(f"MNTG energía: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
